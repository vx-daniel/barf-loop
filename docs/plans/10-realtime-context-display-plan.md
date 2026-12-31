# Plan: Real-Time Context Growth Display

## Overview
Add live context size updates during Claude execution instead of showing only the final result.

**Current:** Context shown once after completion
```
[Claude runs...]
INFO: Context: 102390 / 200000 (51%)
```

**Target:** Progressive updates during execution
```
INFO: Context: 10230 / 200000 (5%)
INFO: Context: 45890 / 200000 (22%)
INFO: Context: 102390 / 200000 (51%)
```

## Implementation Approach

### Core Mechanism
Insert a stream monitor between Claude output and log file using bash process substitution:

```
claude | context_monitor_stream "$model" | tee "$log_file"
         ↓
    Parse usage objects in real-time
    Display progressive updates
```

### Changes Required

#### 1. Add Stream Monitoring Functions
**File:** `/home/daniel/Projects/barf-loop/src/lib/context.sh`
**Location:** After line 33 (after `context_parse_usage`)

Add three new functions:

- **`context_monitor_stream()`** - Main monitor that:
  - Reads stdin line-by-line
  - Parses usage objects with jq (same logic as `context_parse_usage`)
  - Passes all lines through to stdout (for tee/logging)
  - Calls display update when context changes

- **`context_display_update()`** - Display handler that:
  - Formats using existing `context_status_line()`
  - Prints with carriage return (`\r`) to overwrite same line
  - Only displays if stderr is TTY (`[[ -t 2 ]]`)

- **`context_display_clear()`** - Cleanup that:
  - Clears progress line before other output
  - Prevents conflicts with spinner messages

#### 2. Modify Claude Execution Pipeline
**File:** `/home/daniel/Projects/barf-loop/src/barf`
**Function:** `run_claude_iteration()`

**Line 174-177:** Insert monitor in pipe
```bash
# OLD:
substitute_prompt_vars "$prompt_file" | claude -p \
    --output-format stream-json \
    --model "$model" \
    --verbose 2>&1 | tee "$log_file"

# NEW:
substitute_prompt_vars "$prompt_file" | claude -p \
    --output-format stream-json \
    --model "$model" \
    --verbose 2>&1 | context_monitor_stream "$model" | tee "$log_file"
```

**Line 178-179:** Clear progress before spinner completion
```bash
# Add before spinner_done:
context_display_clear
spinner_done "$duration"
```

#### 3. Optional: Clarify Final Context Display
**File:** `/home/daniel/Projects/barf-loop/src/barf`
**Line 244:** Add "Final" prefix to distinguish from real-time updates

```bash
# OPTIONAL:
info "Final $(context_status_line "$context_usage" "$model")"
```

## Technical Details

### Stream-JSON Parsing
- Each line contains a JSON object
- Filter: `parent_tool_use_id == null` (main context only)
- Extract: `cache_creation_input_tokens + cache_read_input_tokens`
- Update only when value changes (track `last_context`)

### TTY Handling
- Check `[[ -t 2 ]]` before displaying (stderr)
- Non-TTY (CI/logs): silently pass through
- TTY: overwrite line with `\r` prefix

### Performance
- Line-by-line processing (no buffering delays)
- jq parse per line (fast, ~10-20 updates typical)
- Can throttle later if needed (max 1 update/sec)

## Critical Files
- `/home/daniel/Projects/barf-loop/src/lib/context.sh` - Add 3 functions (~50 lines)
- `/home/daniel/Projects/barf-loop/src/barf` - Modify 2 locations in `run_claude_iteration()`

## Verification

### Test 1: TTY Display
```bash
barf build --issue=001
# Expected: See context updates during execution
# Expected: Final "Context: X / Y (Z%)" at end
```

### Test 2: Non-TTY (No Spam)
```bash
barf build --issue=001 2>&1 | cat
# Expected: No extra lines in stderr stream
# Expected: Log files unchanged
```

### Test 3: Log Integrity
```bash
# Compare log format before/after
diff <(jq . .logs/iteration_OLD.json) <(jq . .logs/iteration_NEW.json)
# Expected: Identical structure
```

### Test 4: Edge Cases
- Empty usage data (new iteration): No crash, displays when available
- Parse errors: Silent fallback (jq wrapped in `|| echo ""`)
- Rapid updates: Display tracks changes correctly

## Rollback
If issues arise, remove `| context_monitor_stream "$model"` from the pipe. All new functions are additive - no breaking changes to existing code.
