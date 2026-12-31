# Timeout Error Handling Analysis

**Date:** 2026-02-05
**Agent:** error-detective
**Scope:** Error handling patterns, exit codes, timeout implementation
**Related Issues:** #007 (Add Timeout Protection for Claude Execution)

---

## Executive Summary

Analyzed barf's error handling architecture to determine best practices for implementing timeout error handling. Current system uses 7 distinct exit codes, structured error messages, and consistent user feedback patterns. **Recommendation: Use existing EXIT_GENERAL_ERROR (1) for timeouts** rather than adding new exit code, with actionable error messages following established conventions.

---

## Current Exit Code Architecture

### Exit Codes Defined (`src/lib/errors.sh:6-12`)

```bash
readonly EXIT_SUCCESS=0              # Success
readonly EXIT_GENERAL_ERROR=1        # General execution error
readonly EXIT_INVALID_USAGE=2        # CLI usage error
readonly EXIT_ISSUE_NOT_FOUND=3      # Missing issue file
readonly EXIT_TESTS_FAILED=4         # Test validation failed
readonly EXIT_CONTEXT_OVERFLOW=5     # Context threshold exceeded
readonly EXIT_MISSING_DEPENDENCY=6   # Required command missing
```

### Exit Code Documentation (`src/lib/output.sh:58-66`)

Help text documents all exit codes for users:

```
EXIT CODES:
    0   Success
    1   General error
    2   Invalid usage
    3   Issue not found
    4   Tests failed
    5   Context overflow
    6   Missing dependency
```

### Exit Code Usage Pattern Analysis

| Exit Code | Purpose | When Used | Examples |
|-----------|---------|-----------|----------|
| 0 | Success | Normal completion | All successful executions |
| 1 | General error | Runtime/execution failures | Config validation, state transitions, unknown errors |
| 2 | Invalid usage | CLI parsing errors | Invalid flags, unknown options, mode errors |
| 3 | Issue not found | Missing issue files | Auto-select fails, explicit issue missing |
| 4 | Tests failed | Validation failures | TEST_COMMAND fails (future use) |
| 5 | Context overflow | Context threshold exceeded | Currently unused (handled internally) |
| 6 | Missing dependency | Required tools unavailable | `jq`, `claude`, `git` missing |

**Key Insight:** EXIT_CONTEXT_OVERFLOW (5) is defined but **never used as exit code**. Context overflow is handled internally through issue splitting/escalation, not as fatal error.

---

## Error Reporting Patterns

### 1. Die Function (`src/lib/errors.sh:19-31`)

Primary error exit mechanism with smart defaults:

```bash
die() {
    local code="${1:-$EXIT_GENERAL_ERROR}"
    local message="${2:-Unknown error}"

    # If first arg is not a number, treat it as message with default code
    if ! [[ "$code" =~ ^[0-9]+$ ]]; then
        message="$code"
        code="$EXIT_GENERAL_ERROR"
    fi

    echo "ERROR: $message" >&2
    exit "$code"
}
```

**Usage patterns:**
- `die "Simple message"` → Exits with code 1
- `die 2 "Invalid flag"` → Exits with custom code
- `die "$EXIT_INVALID_USAGE" "Bad option"` → Exits with named constant

### 2. Structured Error Messages

Codebase uses **actionable error messages** with:
- Problem description
- Context information
- Suggested solutions
- Examples/commands

**Pattern:** `error_<category>()` functions (`src/lib/errors.sh:34-77`)

#### Example: `error_issue_not_found()`

```bash
error_issue_not_found() {
    local issue_id="$1"
    local issues_dir="${ISSUES_DIR:-issues}"

    cat >&2 <<EOF
Issue '$issue_id' not found

Searched for: $issues_dir/$issue_id.md
Directory contents:
$(ls -1 "$issues_dir"/*.md 2>/dev/null | head -5 || echo '  (none)')

To create a new issue:
  cp $issues_dir/TEMPLATE.md $issues_dir/$issue_id.md
EOF
}
```

**Structure:**
1. What happened (problem)
2. Context (where searched, what exists)
3. Solution (how to fix)
4. Example command

### 3. User Feedback Functions (`src/lib/output.sh:183-221`)

Progressive feedback during execution:

```bash
spinner() {
    local message="$1"
    echo -en "⏳ $message... "
}

spinner_done() {
    local duration="${1:-0}"
    echo -e "${GREEN}✓${RESET} Done (${duration}s)"
}

spinner_fail() {
    local message="${1:-Failed}"
    echo -e "${RED}✗${RESET} $message"
}

warn() {
    echo -e "${YELLOW}WARNING:${RESET} $*" >&2
}

info() {
    echo -e "${BLUE}INFO:${RESET} $*"
}
```

**Visual elements:**
- ⏳ = Operation in progress
- ✓ = Success (green)
- ✗ = Failure (red)
- INFO: = Informational (blue)
- WARNING: = Non-fatal issues (yellow)

---

## Timeout Implementation in Context

### Issue #007 Proposed Implementation

From `/home/daniel/Projects/barf-loop/issues/007.md.working`:

```bash
# Handle timeout
if [[ $monitor_exit -eq 124 ]]; then
    spinner_fail "Timed out after ${timeout_sec}s"
    die "$EXIT_GENERAL_ERROR" "Claude execution timed out after ${timeout_sec} seconds

This might indicate:
  - Network issues
  - Claude API problems
  - Issue complexity exceeding time limits

You can increase timeout in .barfrc:
  CLAUDE_TIMEOUT=7200  # 2 hours"
```

**Key details:**
- Exit code 124 from GNU `timeout` command
- Uses `spinner_fail()` for visual feedback
- Uses `die()` with `EXIT_GENERAL_ERROR` (1)
- Structured error message with diagnostics + solutions

### Similar Pattern: Context Overflow Interruption

Existing `kill -TERM` usage in `/home/daniel/Projects/barf-loop/src/lib/context.sh:131-133`:

```bash
if [[ -n "$claude_pid" ]] && kill -0 "$claude_pid" 2>/dev/null; then
    # Send SIGTERM for clean shutdown
    kill -TERM "$claude_pid" 2>/dev/null || true
fi
```

**Pattern:** Check process exists (`kill -0`), send graceful termination (`kill -TERM`), ignore errors (`|| true`)

### Current Execution Path (`src/barf:156-211`)

```bash
run_claude_iteration() {
    # ... setup ...

    {
        substitute_prompt_vars "$prompt_file" | {
            claude -p \
                --permission-mode acceptEdits \
                --output-format stream-json \
                --model "$model" \
                --verbose 2>&1 &
            local claude_pid=$!
            echo "$claude_pid" > "$claude_pid_file"
            wait "$claude_pid"  # <-- NO TIMEOUT HERE
        } | context_monitor_stream "$model" "$claude_pid_file" > "$log_file"
    } || monitor_exit=$?

    # Return codes: 0=success, 1=overflow, 2=error
    if [[ $monitor_exit -eq 1 ]]; then
        spinner_done "$duration"
        return 1  # Overflow detected during execution
    elif [[ $monitor_exit -eq 0 ]]; then
        spinner_done "$duration"
        return 0  # Success
    else
        spinner_fail "Claude exited with error"
        return 2  # Other error
    fi
}
```

**Current return codes:**
- 0 = Success
- 1 = Context overflow (handled internally, continues workflow)
- 2 = Error (causes workflow exit)

---

## Analysis: Should We Add EXIT_TIMEOUT?

### Arguments Against New Exit Code

1. **Semantic Overlap**: Timeout is execution failure, not unique category
   - EXIT_GENERAL_ERROR already covers runtime failures
   - Timeout = Claude execution failed (general error)

2. **User Impact**: Exit codes primarily for scripting/automation
   - Users read error messages, not exit codes
   - Actionable message more valuable than unique code

3. **Consistency**: Similar errors use EXIT_GENERAL_ERROR
   - Config validation failures: EXIT_GENERAL_ERROR
   - State transition errors: EXIT_GENERAL_ERROR
   - Unknown errors: EXIT_GENERAL_ERROR

4. **Exit Code Semantics**: Standard Unix/Linux conventions
   - 0 = success
   - 1 = general/catchall error
   - 2 = misuse of shell command (usage error)
   - 3-125 = application-specific (rarely needed)
   - 126 = command cannot execute
   - 127 = command not found
   - 128+N = fatal signal N

   **Barf follows this pattern correctly**. Adding EXIT_TIMEOUT=7 doesn't provide value.

5. **Maintenance**: More exit codes = more complexity
   - Documentation overhead (help text, README, tests)
   - Test coverage requirements
   - User learning curve

### Arguments For New Exit Code

1. **Automation**: Scripts could distinguish timeout from other errors
2. **Retry Logic**: Could implement timeout-specific retry strategies
3. **Monitoring**: Could track timeout rates separately

**Rebuttal:** These are achievable through:
- Error message parsing (reliable with structured output)
- Return codes within functions (non-exit codes)
- Logging structured data

### Recommendation: Use EXIT_GENERAL_ERROR

**Decision: Do NOT add EXIT_TIMEOUT**

**Rationale:**
- Timeout is execution failure → General error (code 1)
- Error message provides actionable context
- Follows established patterns in codebase
- Reduces complexity

If automation needs timeout detection:
```bash
if barf plan --issue=001 2>&1 | grep -q "timed out"; then
    # Handle timeout specifically
fi
```

---

## Timeout Error Message Best Practices

### Template Based on Codebase Patterns

```bash
error_timeout() {
    local timeout_sec="$1"
    local elapsed_min=$(( timeout_sec / 60 ))

    cat >&2 <<EOF
Claude execution timed out after ${timeout_sec} seconds (${elapsed_min} minutes)

This might indicate:
  - Network connectivity issues
  - Claude API problems or rate limiting
  - Issue complexity requiring more time
  - Hanging subprocess or deadlock

Troubleshooting:
  1. Check network connection
  2. Retry the operation (may be transient)
  3. Increase timeout in .barfrc:
       CLAUDE_TIMEOUT=7200  # 2 hours
  4. Break issue into smaller subtasks

For more help: barf --help
EOF
}
```

**Follows established conventions:**
- Problem statement (what happened)
- Context/diagnostics (why it might happen)
- Solutions (numbered, actionable)
- Reference to documentation

### Usage in `run_claude_iteration()`

```bash
# Handle timeout (exit code 124 from GNU timeout)
if [[ $monitor_exit -eq 124 ]]; then
    local duration=$((SECONDS - start_time))
    spinner_fail "Timed out after ${duration}s"

    error_timeout "$timeout_sec"
    exit "$EXIT_GENERAL_ERROR"
fi
```

**Pattern:**
1. Visual feedback: `spinner_fail()`
2. Structured error: `error_timeout()`
3. Exit with standard code: `EXIT_GENERAL_ERROR`

---

## Configuration Pattern for CLAUDE_TIMEOUT

### Add to `.barfrc.example`

```bash
# ==================== Execution ====================
# Claude execution timeout (seconds, 0=unlimited)
# Default: 3600 (1 hour)
CLAUDE_TIMEOUT=3600

# Examples:
#   30 minutes: CLAUDE_TIMEOUT=1800
#   2 hours:    CLAUDE_TIMEOUT=7200
#   Unlimited:  CLAUDE_TIMEOUT=0  (not recommended)
```

**Location:** After "Modes" section, before "Models" section

**Rationale:**
- Execution setting, not model/mode setting
- Clear default with explanation
- Examples for common use cases
- Warning about unlimited

### Validation in `src/lib/config.sh`

```bash
# Validate CLAUDE_TIMEOUT
if [[ -n "$CLAUDE_TIMEOUT" ]]; then
    if ! [[ "$CLAUDE_TIMEOUT" =~ ^[0-9]+$ ]]; then
        die "$EXIT_GENERAL_ERROR" "CLAUDE_TIMEOUT must be numeric (got: $CLAUDE_TIMEOUT)"
    fi

    if [[ "$CLAUDE_TIMEOUT" -lt 0 ]]; then
        die "$EXIT_GENERAL_ERROR" "CLAUDE_TIMEOUT must be non-negative (got: $CLAUDE_TIMEOUT)"
    fi

    if [[ "$CLAUDE_TIMEOUT" -gt 0 && "$CLAUDE_TIMEOUT" -lt 300 ]]; then
        warn "CLAUDE_TIMEOUT very short ($CLAUDE_TIMEOUT seconds) - iterations may timeout prematurely"
    fi
fi
```

**Follows existing validation pattern** from config.sh lines 51-81.

---

## Test Coverage for Timeout Errors

### Unit Tests (`tests/unit/errors.bats`)

Should NOT add timeout-specific exit code tests (not adding new code).

### Integration Tests (`tests/integration/cli.bats` or new file)

```bash
@test "Claude execution respects timeout" {
    setup_test_issue "001" "NEW"

    # Set short timeout for fast test
    export CLAUDE_TIMEOUT=5

    # Mock Claude to hang
    function claude() {
        sleep 100  # Longer than timeout
        return 0
    }
    export -f claude

    # Run should timeout
    run timeout 10 barf plan --issue=001 --max=1

    # Should exit with general error
    [ "$status" -eq 1 ]

    # Should have timeout message
    [[ "$output" =~ "timed out" ]] || [[ "$output" =~ "timeout" ]]

    # Should suggest solution
    [[ "$output" =~ "CLAUDE_TIMEOUT" ]] || [[ "$output" =~ ".barfrc" ]]
}

@test "timeout command missing falls back gracefully" {
    setup_test_issue "001" "NEW"

    # Mock timeout as unavailable
    PATH="/tmp/empty:$PATH"  # No timeout command

    # Should warn but continue (with risk of hang)
    run barf plan --issue=001 --max=1

    [[ "$output" =~ "timeout.*not available" ]] || [[ "$output" =~ "running without timeout" ]]
}

@test "CLAUDE_TIMEOUT=0 disables timeout" {
    setup_test_issue "001" "NEW"
    export CLAUDE_TIMEOUT=0

    # Mock Claude with reasonable delay
    function claude() {
        sleep 2
        echo '{"type":"message_start","message":{"usage":{"input_tokens":100}}}'
        return 0
    }
    export -f claude

    # Should complete without timeout
    run barf plan --issue=001 --max=1
    [ "$status" -eq 0 ] || [ "$status" -eq 1 ]  # Success or overflow, but not error
}
```

**Test strategy:**
- Fast tests (5-10 second timeouts)
- Mock Claude for controllable behavior
- Verify exit codes match EXIT_GENERAL_ERROR
- Verify error messages are actionable
- Test edge cases (0, missing command)

---

## Platform Compatibility Notes

### GNU timeout Command

| Platform | Availability | Installation |
|----------|--------------|--------------|
| Linux | ✅ Standard (coreutils) | Pre-installed |
| macOS | ⚠️ Requires install | `brew install coreutils` |
| WSL | ✅ Standard | Pre-installed |
| BSD | ⚠️ Different syntax | May need gtimeout |

### Graceful Degradation

```bash
check_timeout_available() {
    if command -v timeout &>/dev/null; then
        # Verify it's GNU timeout (has --kill-after)
        if timeout --help 2>&1 | grep -q "kill-after"; then
            return 0
        fi
    fi
    return 1
}

# In run_claude_iteration()
if check_timeout_available; then
    timeout --kill-after=30 "$timeout_sec" claude ...
else
    warn "timeout command not available - running without timeout protection"
    claude ...
fi
```

**Strategy:**
- Check for timeout command availability
- Warn user if unavailable
- Continue execution (accept risk vs. failing)
- Document installation in error message

---

## Spinner Integration

### Current Spinner Flow

```bash
spinner "Running Claude ($model)"    # Start
# ... execute ...
spinner_done "$duration"             # Success
# OR
spinner_fail "Error message"         # Failure
```

### Timeout Spinner Flow

```bash
spinner "Running Claude ($model)"

# ... execute with timeout ...

if [[ $timeout_exit -eq 124 ]]; then
    spinner_fail "Timed out after ${timeout_sec}s"
    error_timeout "$timeout_sec"
    return 2  # Error
else
    spinner_done "$duration"
    return 0  # Success
fi
```

**Key:** `spinner_fail()` provides immediate visual feedback, `error_timeout()` provides detailed diagnostics.

---

## Error Correlation Points

### Timeout vs Context Overflow

**Different scenarios:**

| Scenario | Trigger | Exit Code | Recovery |
|----------|---------|-----------|----------|
| Context overflow | Token threshold | N/A (internal) | Split/escalate |
| Timeout | Time limit | 1 (general) | Retry/increase |

**Both use SIGTERM** for clean shutdown:
- Context: `kill -TERM "$claude_pid"` (line 133)
- Timeout: `timeout --kill-after=30` (SIGTERM → SIGKILL)

**Potential confusion:** User sees process killed, unclear if timeout or overflow.

**Solution:** Distinct messages
- Context: "Context threshold exceeded during iteration"
- Timeout: "Claude execution timed out after N seconds"

### Timeout vs Network Errors

**Similar symptoms:**
- Both cause Claude to fail
- Both might manifest as timeouts
- Both need retry logic

**Differentiation:**
- Timeout: Reaches time limit (exit 124)
- Network: Claude exits with error (exit 1 from claude CLI)
- Timeout message: References time
- Network message: References API/connection

---

## Logging Recommendations

### Log Level for Timeout

```bash
log_error "Claude execution timed out after ${timeout_sec}s"
log_error "Last known activity: ${last_activity}"
log_error "Partial context usage: ${partial_tokens} tokens"
```

**Rationale:**
- ERROR level: Execution failed (not warning)
- Include diagnostics: Timeout duration, partial progress
- Enable debugging: Last activity, context state

### Log Context Around Timeout

```bash
# Before timeout
log_info "Starting Claude execution (timeout: ${timeout_sec}s)"

# During execution
log_debug "Claude running, current context: ${current_tokens}"

# On timeout
log_error "Timeout reached after ${elapsed}s (limit: ${timeout_sec}s)"
log_error "Claude PID: $claude_pid (sending SIGTERM)"
```

---

## Summary of Recommendations

### 1. Exit Code: Use EXIT_GENERAL_ERROR (1)

**Do NOT add EXIT_TIMEOUT** - timeout is general execution failure.

### 2. Error Message: Actionable, Structured

Follow `error_<category>()` pattern:
- Problem statement
- Diagnostic context
- Numbered solutions
- Examples

### 3. Configuration: Add CLAUDE_TIMEOUT

- Default: 3600 seconds (1 hour)
- Location: .barfrc "Execution" section
- Validation: Numeric, non-negative, warn if <300

### 4. User Feedback: Spinner + Error Function

```bash
spinner_fail "Timed out after ${duration}s"
error_timeout "$timeout_sec"
exit "$EXIT_GENERAL_ERROR"
```

### 5. Platform Compatibility: Graceful Degradation

- Check for GNU timeout
- Warn if unavailable
- Continue execution (accept risk)

### 6. Testing: Integration, Not Unit

- Mock Claude behavior
- Verify exit code = 1
- Verify message actionability
- Test edge cases

### 7. Logging: ERROR level with context

- Duration, partial progress
- Enable post-mortem debugging

---

## Implementation Checklist

- [ ] Add CLAUDE_TIMEOUT to .barfrc.example
- [ ] Add CLAUDE_TIMEOUT validation in config.sh
- [ ] Create error_timeout() function in errors.sh
- [ ] Integrate timeout command in run_claude_iteration()
- [ ] Check for timeout availability with fallback
- [ ] Handle exit code 124 with spinner_fail + error_timeout
- [ ] Add integration tests
- [ ] Update help text if needed (document timeout config)
- [ ] Verify cross-platform (Linux/macOS)
- [ ] Test with actual hanging Claude (manual QA)

---

## Files to Modify

| File | Changes | Lines |
|------|---------|-------|
| `src/barf` | Add timeout wrapper in run_claude_iteration() | ~156-211 |
| `src/lib/errors.sh` | Add error_timeout() function | ~78+ |
| `src/lib/config.sh` | Add CLAUDE_TIMEOUT validation | ~50-90 |
| `.barfrc.example` | Document CLAUDE_TIMEOUT setting | ~35+ |
| `tests/integration/timeout.bats` | Add timeout tests (new file) | NEW |

**Total estimated changes:** ~100 lines

---

## References

- **Issue #007:** `/home/daniel/Projects/barf-loop/issues/007.md.working`
- **Current error handling:** `/home/daniel/Projects/barf-loop/src/lib/errors.sh`
- **Execution logic:** `/home/daniel/Projects/barf-loop/src/barf:156-211`
- **Context interruption:** `/home/daniel/Projects/barf-loop/src/lib/context.sh:131-133`
- **GNU timeout docs:** https://www.gnu.org/software/coreutils/manual/html_node/timeout-invocation.html
- **Exit code conventions:** Advanced Bash-Scripting Guide, Appendix E

---

**Analysis complete.** Timeout errors should use EXIT_GENERAL_ERROR (1) with structured, actionable error messages following established codebase patterns. No new exit code needed.
