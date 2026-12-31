# Real-Time Context Overflow Interruption

## Problem Statement

Currently, when Claude exceeds the context threshold during execution:
1. Real-time monitor shows "THRESHOLD" warning (informational only)
2. Claude continues to completion
3. **After** iteration finishes, overflow is detected
4. Next iteration gets split prompt

**User requirement:** Stop Claude **immediately** when threshold is exceeded, capture partial context, then resume with split prompt.

## Technical Architecture Analysis

### Current Pipeline
```bash
substitute_prompt_vars "$prompt_file" | claude -p ... 2>&1 | \
    context_monitor_stream "$model" > "$log_file"
```

**Process tree:**
```
barf (main shell)
 └─ pipeline:
     ├─ substitute_prompt_vars (subshell)
     ├─ claude CLI (child process) ← TARGET TO INTERRUPT
     ├─ context_monitor_stream (main shell, reads from pipe)
     └─ redirect to log file
```

### Key Insight from Exploration

The `context_monitor_stream()` function:
- Runs in the main barf shell (not a subshell)
- Reads from Claude's stdout via pipe
- **Can detect threshold in real-time** (already does for display)
- **Cannot access Claude's PID** (not captured in current code)

## Solution Design

### Approach: Signal File Communication

Since `context_monitor_stream()` can't directly kill Claude (no PID), use a **signal file** that the parent monitors:

1. **Monitor detects threshold** → writes signal file
2. **Parent barf process** → detects signal file, kills Claude
3. **Cleanup** → captures partial log, prepares for split
4. **Resume** → runs iteration with split prompt

### Implementation Plan

#### 1. Capture Claude Process PID

**Location:** `src/barf` lines 174-177 (run_claude_iteration)

**Current code:**
```bash
substitute_prompt_vars "$prompt_file" | claude -p ... 2>&1 | \
    context_monitor_stream "$model" > "$log_file"
```

**Modified code:**
```bash
# Launch Claude with PID tracking
local claude_cmd="claude -p --permission-mode acceptEdits --output-format stream-json --model \"$model\" --verbose"
local claude_pid_file
claude_pid_file=$(mktemp)

# Use process substitution to capture PID
substitute_prompt_vars "$prompt_file" | {
    $claude_cmd 2>&1 &
    local claude_pid=$!
    echo "$claude_pid" > "$claude_pid_file"
    wait "$claude_pid"
} | context_monitor_stream "$model" "$claude_pid_file" > "$log_file"
```

**Why this works:**
- Background Claude with `&` to get its PID
- Write PID to temp file immediately
- Pass PID file to monitor
- Use `wait` to preserve pipeline behavior

#### 2. Modify context_monitor_stream to Signal Overflow

**Location:** `src/lib/context.sh` lines 56-122

**Add overflow detection logic:**
```bash
context_monitor_stream() {
    local model="$1"
    local claude_pid_file="${2:-}"  # Optional PID file
    local last_context=0
    local current_tool=""
    local overflow_signaled=false

    # Create temp files for spinner process communication
    local context_file tool_file overflow_file
    context_file=$(mktemp)
    tool_file="${context_file}.tool"
    overflow_file="${context_file}.overflow"
    trap "rm -f '$context_file' '$tool_file' '$overflow_file'" EXIT

    # ... existing setup code ...

    while IFS= read -r line; do
        echo "$line"  # Pass-through

        # Extract usage and tool name (existing code)
        # ...

        # Check for threshold overflow in real-time
        if [[ -n "$current_context" && "$current_context" -gt "$last_context" ]]; then
            last_context="$current_context"
            echo "$last_context" > "$context_file"

            # NEW: Check if threshold exceeded
            local threshold
            threshold=$(get_context_threshold "$model")

            if [[ "$last_context" -ge "$threshold" && "$overflow_signaled" == false ]]; then
                overflow_signaled=true
                echo "OVERFLOW:$last_context" > "$overflow_file"

                # Signal parent to stop Claude if PID available
                if [[ -n "$claude_pid_file" && -f "$claude_pid_file" ]]; then
                    local claude_pid
                    claude_pid=$(cat "$claude_pid_file" 2>/dev/null)
                    if [[ -n "$claude_pid" ]]; then
                        # Send SIGTERM for clean shutdown
                        kill -TERM "$claude_pid" 2>/dev/null || true
                    fi
                fi
            fi
        fi
    done

    # Cleanup: check if overflow occurred
    if [[ -f "$overflow_file" ]]; then
        # Signal overflow to parent via exit code
        return 1
    fi
}
```

**Key changes:**
- Accept optional `claude_pid_file` parameter
- Track `overflow_signaled` flag (only signal once)
- When threshold exceeded:
  - Write overflow file with context value
  - Read Claude PID from file
  - Send SIGTERM to Claude process
  - Return exit code 1 to signal overflow

#### 3. Handle Interrupted Iteration in Parent

**Location:** `src/barf` lines 240-271

**Current flow:**
```bash
run_claude_iteration "$model" "$prompt_file" "$log_file"

# Parse final usage
context_usage=$(context_parse_usage "$log_file")
if ! context_check_overflow "$context_usage" "$model"; then
    # Handle overflow
fi
```

**Modified flow:**
```bash
local claude_result=0
run_claude_iteration "$model" "$prompt_file" "$log_file" || claude_result=$?

if [[ $claude_result -eq 1 ]]; then
    # Overflow detected during execution (interrupted)
    info "Context threshold exceeded during iteration - triggering split"

    # Parse partial usage from incomplete log
    context_usage=$(context_parse_usage "$log_file")
    info "Partial context: $context_usage tokens"

    # Decide split or escalate
    local action
    action=$(context_handle_overflow "$ISSUE_ID")

    if [[ "$action" == "split" ]]; then
        info "Running split iteration (split #$(issue_get_split_count "$ISSUE_ID"))"
        # Switch to split prompt for THIS iteration (don't increment)
        prompt_file="$PROMPTS_DIR/PROMPT_split.md"
        model="${SPLIT_MODEL:-sonnet}"

        # Run split iteration
        log_file=".logs/iteration_${ISSUE_ID}_${iteration}_split.json"
        run_claude_iteration "$model" "$prompt_file" "$log_file"

        # After split, exit workflow
        info "Split iteration completed"
        break
    else
        info "Max splits reached - escalating to extended context model"
        model="${EXTENDED_CONTEXT_MODEL:-opus}"
        # Continue with next iteration using larger model
    fi
elif [[ $claude_result -eq 2 ]]; then
    # Other error
    warn "Claude execution failed"
    break
else
    # Normal completion - check if threshold exceeded
    context_usage=$(context_parse_usage "$log_file")
    info "Final $(context_status_line "$context_usage" "$model")"

    if ! context_check_overflow "$context_usage" "$model"; then
        # Post-iteration overflow (existing behavior)
        # ... existing overflow handling ...
    fi
fi
```

**Key changes:**
- Capture return code from `run_claude_iteration`
- Exit code 1 = overflow during execution
- Run split iteration immediately (don't increment counter)
- Use separate log file for split: `iteration_${ISSUE_ID}_${iteration}_split.json`
- Exit after split completes

#### 4. Update run_claude_iteration Return Codes

**Location:** `src/barf` lines 156-187

**Document return codes:**
```bash
# run_claude_iteration - Execute one Claude iteration with monitoring
# Returns:
#   0 - Success (normal completion)
#   1 - Context overflow detected during execution (interrupted)
#   2 - Other error (Claude CLI failed, invalid prompt, etc.)
run_claude_iteration() {
    # ... existing code ...

    # Capture monitor exit code
    local monitor_exit=$?

    # Return appropriate code
    if [[ $monitor_exit -eq 1 ]]; then
        return 1  # Overflow
    elif [[ ! -s "$log_file" ]]; then
        return 2  # Error (no output)
    else
        return 0  # Success
    fi
}
```

## Testing Strategy

### Unit Tests

**Add to `tests/unit/context.bats`:**
```bash
@test "context_monitor_stream signals overflow when threshold exceeded" {
    # Mock stream with usage that exceeds threshold (80% of 200k = 160k)
    cat > "$TEST_TMPDIR/input.json" <<'EOF'
{"type":"assistant","message":{"usage":{"cache_creation_input_tokens":170000}}}
EOF

    # Create mock PID file
    echo "$$" > "$TEST_TMPDIR/pid"

    # Run monitor (should return 1 for overflow)
    run cat "$TEST_TMPDIR/input.json" | context_monitor_stream "sonnet" "$TEST_TMPDIR/pid"

    [ "$status" -eq 1 ]  # Should return overflow code
}

@test "context_monitor_stream does not signal when under threshold" {
    cat > "$TEST_TMPDIR/input.json" <<'EOF'
{"type":"assistant","message":{"usage":{"cache_creation_input_tokens":100000}}}
EOF

    run cat "$TEST_TMPDIR/input.json" | context_monitor_stream "sonnet" ""

    [ "$status" -eq 0 ]  # Should return success
}
```

### Integration Test Scenario

**Manual test workflow:**
```bash
# 1. Setup test issue with low threshold
cd /tmp/test-barf && barf init
echo "CONTEXT_USAGE_PERCENT=10" > .barfrc  # Trigger at 10% (20k tokens)

# 2. Create issue that will exceed threshold
cat > issues/001.md <<EOF
---
id=001
title=Large Task
state=NEW
---
# Large Task
Write extensive code that will consume >20k tokens of context
EOF

# 3. Run and observe auto-split
barf build --issue=001

# Expected behavior:
# - Iteration 0 starts
# - Threshold exceeded during streaming
# - "Context threshold exceeded during iteration - triggering split"
# - Split iteration runs automatically
# - Exits after split
```

## Edge Cases & Considerations

1. **Race condition:** Claude might finish before SIGTERM is processed
   - **Mitigation:** Check process still exists before killing
   - **Acceptable:** If race occurs, treat as normal completion

2. **Partial log file:** Interrupted log may be incomplete JSON
   - **Mitigation:** `context_parse_usage` handles incomplete files (returns 0)
   - **Acceptable:** Partial context still captures usage up to interrupt point

3. **Multiple tool calls:** Threshold might be exceeded mid-tool-call
   - **Acceptable:** Interruption is clean (SIGTERM), Claude CLI handles gracefully

4. **Signal propagation delay:** SIGTERM might take time to stop Claude
   - **Mitigation:** Use timeout on wait (e.g., wait 5 seconds)
   - **Fallback:** SIGKILL if SIGTERM doesn't work

5. **No PID file (backward compatibility):** If PID file not provided
   - **Behavior:** Monitor returns exit code 1 but can't interrupt
   - **Result:** Parent detects overflow after iteration completes (degraded gracefully)

## Visual User Experience

**Before (current behavior):**
```
⠋ Context Size: [███████████░░░░░░░░] 152000 / 200000 (76%) THRESHOLD
⠙ Context Size: [████████████░░░░░░░] 162000 / 200000 (81%) THRESHOLD
⠹ Context Size: [████████████░░░░░░░] 172000 / 200000 (86%) THRESHOLD
... continues to completion ...
INFO: Final Context Size: [████████████░░░░░░░] 189000 / 200000 (94%)
WARN: Context threshold exceeded!
INFO: Triggering issue split (split #1)
```

**After (new behavior):**
```
⠋ Context Size: [███████████░░░░░░░░] 152000 / 200000 (76%) THRESHOLD
INFO: Context threshold exceeded during iteration - triggering split
INFO: Partial context: 152847 tokens
INFO: Running split iteration (split #1)

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
🔨 Issue 001: Large Task [SPLIT]
Mode: plan | Model: sonnet | Iteration: 0_split
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

⠋ Context Size: [███░░░░░░░░▒▒▒░░░░░░] 45000 / 200000 (22%)
... split completes ...
INFO: Split iteration completed
```

## Critical Files

- **src/barf** (lines 156-187) - `run_claude_iteration()` with PID capture
- **src/barf** (lines 240-271) - Overflow handling with immediate split
- **src/lib/context.sh** (lines 56-122) - `context_monitor_stream()` real-time interruption
- **tests/unit/context.bats** - New tests for overflow signaling

## Configuration

**User control via .barfrc:**
```bash
# Trigger threshold as percentage of model limit
CONTEXT_USAGE_PERCENT=40  # Stop at 40% (80k for sonnet)

# Maximum automatic splits before escalation
MAX_AUTO_SPLITS=3

# Model to use for split iterations
SPLIT_MODEL="sonnet"

# Model to use when max splits reached
EXTENDED_CONTEXT_MODEL="opus"
```

## Verification Steps

1. **Unit tests:** `bats tests/unit/context.bats` - verify overflow signaling
2. **Integration test:** Run workflow with low threshold, observe auto-split
3. **Log inspection:** Check `iteration_${id}_${n}_split.json` exists and is valid
4. **Manual interrupt:** Press Ctrl+C during threshold warning, verify graceful handling
5. **No regression:** Run existing tests to ensure normal flow unaffected

## Expected Outcome

1. **Immediate interruption:** When threshold exceeded, Claude stops within ~1 second
2. **Partial context captured:** Log file contains stream up to interruption point
3. **Automatic split:** Split iteration runs immediately without manual intervention
4. **Clean exit:** After split completes, workflow exits (doesn't continue original task)
5. **User visibility:** Clear messaging about why interruption occurred and what's happening
6. **Backward compatible:** If PID unavailable, degrades to post-iteration overflow check
