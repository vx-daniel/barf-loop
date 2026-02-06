# Timeout Implementation Analysis for run_claude_iteration()

**Date:** 2026-02-05
**Scope:** Timeout mechanism for Claude execution in `src/barf:156-211`
**Related Issue:** #007 (Add Timeout Protection)

## Executive Summary

Analysis reveals **complex but manageable** timeout implementation requirements. Current architecture already has PID tracking and signal handling infrastructure (for context overflow interruption). Adding timeout extends this pattern.

**Key Finding:** The existing overflow interruption mechanism (SIGTERM) at line 133 provides the foundation - timeout implementation follows same pattern.

**Risk Level:** MEDIUM - Process management complexity but proven pattern exists.

## Current Architecture Analysis

### 1. Execution Flow (Lines 156-211)

```bash
run_claude_iteration() {
    local model="$1"
    local prompt_file="$2"
    local log_file="$3"

    # Setup (lines 162-180)
    - Dry-run check
    - Spinner initialization
    - PID file creation (mktemp)
    - CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=100

    # Execution with monitoring (lines 181-195)
    {
        substitute_prompt_vars | {
            claude ... &           # Background Claude
            local claude_pid=$!    # Capture PID
            echo "$claude_pid" > "$claude_pid_file"
            wait "$claude_pid"     # Wait for completion
        } | context_monitor_stream | tee "$log_file"
    } || monitor_exit=$?

    # Exit code handling (lines 200-210)
    - 0 = success
    - 1 = overflow (interrupted)
    - 2 = other error
}
```

**Critical Observations:**

1. **PID captured and stored** - Ready for timeout signal
2. **Process backgrounded** - Essential for timeout control
3. **Monitor can interrupt** - SIGTERM at context.sh:133
4. **Exit codes structured** - Need new code for timeout (3?)

### 2. Context Monitor Integration (context.sh:60-152)

The `context_monitor_stream()` function:

**Already implements interruption:**
```bash
# Lines 123-136
if [[ "$last_context" -ge "$threshold" ]]; then
    overflow_detected=true

    if [[ -n "$claude_pid_file" && -f "$claude_pid_file" ]]; then
        claude_pid=$(cat "$claude_pid_file")
        if kill -0 "$claude_pid" 2>/dev/null; then
            kill -TERM "$claude_pid" 2>/dev/null || true  # Clean shutdown
        fi
    fi
fi
```

**Timeout implementation mirrors this:**
- Same PID file access
- Same signal delivery (SIGTERM)
- Same defensive checks (kill -0)

### 3. Signal Handling Assessment

**Current signal usage:**
- SIGTERM: Context overflow interruption (line 133)
- RETURN trap: PID file cleanup (line 176)
- EXIT trap: Issue unlock (line 229)

**Timeout signal options:**
1. **SIGTERM** (recommended) - Same as overflow, clean shutdown
2. SIGKILL - Last resort, prevents cleanup
3. SIGINT - User interruption convention

**Recommendation:** Use SIGTERM for timeout (consistent with overflow).

### 4. Exit Code Structure

**Current codes:**
```bash
# run_claude_iteration return values
0 = success
1 = overflow (context threshold exceeded)
2 = other error (Claude crash, permission issues, etc.)
```

**Proposed addition:**
```
3 = timeout (execution exceeded time limit)
```

**Rationale:**
- Distinct from overflow (different recovery strategy)
- Allows specific timeout handling in run_loop
- Maintains backwards compatibility (0/1/2 unchanged)

## Integration Points

### 1. Process Management Interface

**PID file already available:**
```bash
local claude_pid_file=$(mktemp)
trap "rm -f '$claude_pid_file'" RETURN
```

**Timeout mechanism needs:**
- Read PID from file
- Start timeout background process
- Kill timeout on completion
- Detect timeout vs normal exit

### 2. Timeout Process Pattern

**Option A: Background timeout killer (recommended)**
```bash
# Start timeout watchdog
{
    sleep "$TIMEOUT_SECONDS"
    if [[ -f "$claude_pid_file" ]]; then
        claude_pid=$(cat "$claude_pid_file")
        if kill -0 "$claude_pid" 2>/dev/null; then
            echo "TIMEOUT" > "$timeout_flag_file"
            kill -TERM "$claude_pid" 2>/dev/null
        fi
    fi
} &
local timeout_pid=$!

# Run Claude (existing code)
...

# Cancel timeout if completed
kill -0 "$timeout_pid" 2>/dev/null && kill -TERM "$timeout_pid"
```

**Option B: Integrate into context_monitor_stream**
- Add timeout tracking to monitoring loop
- Check elapsed time during stream processing
- More integrated but increases complexity

**Recommendation:** Option A - cleaner separation of concerns.

### 3. Compatibility with Process Substitution

**Current pipeline:**
```bash
{
    substitute_prompt_vars "$prompt_file" | {
        claude -p ... &
        local claude_pid=$!
        echo "$claude_pid" > "$claude_pid_file"
        wait "$claude_pid"
    } | context_monitor_stream ... > "$log_file"
} || monitor_exit=$?
```

**Timeout compatibility concerns:**
1. Subshells may mask signals
2. Pipeline failures propagate correctly via `|| monitor_exit=$?`
3. Timeout flag must be visible to parent

**Solution:** Use temp file for timeout flag (like PID file).

### 4. Configuration Integration

**Existing timeout-related config:**
- MAX_ITERATIONS - Limits loop count, not execution time
- CONTEXT_USAGE_PERCENT - Triggers overflow, not timeout

**New config needed:**
```bash
# .barfrc
CLAUDE_TIMEOUT_SECONDS=3600    # 1 hour default
CLAUDE_TIMEOUT_ENABLED=true    # Allow disabling
```

**Fallback:** Use environment variable if not in config (CLAUDE_TIMEOUT).

## Risk Assessment

### High-Risk Areas

**1. Race Conditions**
- **Risk:** Timeout fires just as Claude completes
- **Mitigation:** Check process exists before killing (kill -0)
- **Impact:** Could flag timeout incorrectly

**2. Signal Delivery Failure**
- **Risk:** Claude ignores SIGTERM (hung, blocking I/O)
- **Mitigation:** Escalate to SIGKILL after grace period (5s)
- **Impact:** Unclean shutdown, potential data loss

**3. PID File Race**
- **Risk:** Timeout reads PID file before written
- **Mitigation:** Small sleep after backgrounding (already implicitly safe due to shell execution order)
- **Impact:** Timeout ineffective

**4. Partial Log Output**
- **Risk:** Timeout interrupts before log file fully written
- **Mitigation:** Monitor process buffers output, should flush on SIGTERM
- **Impact:** Missing final usage data (but recoverable from partial log)

### Medium-Risk Areas

**1. Exit Code Collision**
- **Risk:** Claude natively exits with 3 (unlikely but possible)
- **Current:** No exit code 3 observed in testing
- **Mitigation:** Document assumption, add detection

**2. Multiple Signal Sources**
- **Risk:** Overflow and timeout fire simultaneously
- **Mitigation:** First signal wins, both produce exit code (timeout takes precedence)
- **Impact:** Ambiguous failure reason

**3. Cleanup Complexity**
- **Risk:** Timeout process left running after completion
- **Mitigation:** Trap-based cleanup, defensive kill checks
- **Impact:** Resource leak (minor - process exits anyway)

### Low-Risk Areas

**1. Timeout Value Selection**
- **Risk:** Default too short/long
- **Mitigation:** Configurable, reasonable default (3600s)
- **Impact:** User adjustable

**2. Dry-Run Mode**
- **Risk:** Timeout interferes with dry-run
- **Current:** Dry-run returns immediately (lines 162-166)
- **Impact:** None - timeout won't trigger

## Edge Cases

### 1. Claude Hangs vs Slow Execution

**Problem:** Distinguish legitimate long execution from hang.

**Current indicators:**
- Context monitor streams usage updates
- No updates = potential hang

**Timeout approach:**
- Hard time limit regardless of activity
- User must set appropriate timeout for workload

**Recommendation:** Add "last activity" tracking to context monitor.

### 2. Timeout During Overflow Split

**Scenario:** Timeout fires during overflow handling in run_loop (lines 270-308).

**Current flow:**
```bash
if [[ $claude_result -eq 1 ]]; then
    # Overflow handling
    action=$(context_handle_overflow "$ISSUE_ID")
    if [[ "$action" == "split" ]]; then
        # Run split iteration
        run_claude_iteration "$model" "$prompt_file" "$log_file"
    fi
fi
```

**Risk:** Timeout in split iteration handled separately.

**Mitigation:** Timeout applies to each iteration independently (correct behavior).

### 3. Signal Masking in Subshells

**Issue:** Bash subshells inherit signal handlers but may mask some signals.

**Current code:** Multiple nested subshells:
```bash
{
    substitute_prompt_vars | {
        claude & wait
    } | context_monitor_stream
} || monitor_exit=$?
```

**Test:** Verify SIGTERM reaches claude process from parent.

**Fallback:** Use process group kill (kill -TERM -$pgid).

### 4. Timeout Accuracy

**Expected:** Within 1 second of configured timeout.

**Reality:**
- `sleep` accuracy: ~100ms on modern systems
- Signal delivery: <10ms typically
- Process cleanup: Variable (1-5s for SIGTERM)

**Total variance:** ±1-2 seconds acceptable.

### 5. Concurrent Timeouts (Multiple Barf Instances)

**Scenario:** Multiple barf processes running simultaneously.

**Current design:** PID files unique per iteration (different temp files).

**Impact:** No conflict - each instance independent.

## Implementation Recommendations

### 1. Timeout Mechanism Design

**Recommended approach:**

```bash
run_claude_iteration() {
    local model="$1"
    local prompt_file="$2"
    local log_file="$3"

    # Check timeout config
    local timeout_enabled="${CLAUDE_TIMEOUT_ENABLED:-true}"
    local timeout_seconds="${CLAUDE_TIMEOUT_SECONDS:-3600}"

    if [[ "$timeout_enabled" != "true" ]]; then
        timeout_seconds=0  # Disable
    fi

    # ... existing setup code ...

    # Create timeout flag file
    local timeout_flag=""
    if [[ $timeout_seconds -gt 0 ]]; then
        timeout_flag=$(mktemp)
        trap "rm -f '$timeout_flag'" RETURN
    fi

    # Start timeout watchdog (if enabled)
    local timeout_pid=""
    if [[ $timeout_seconds -gt 0 ]]; then
        {
            sleep "$timeout_seconds"

            # Check if Claude still running
            if [[ -f "$claude_pid_file" ]]; then
                local pid
                pid=$(cat "$claude_pid_file" 2>/dev/null || echo "")

                if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
                    # Mark timeout
                    echo "1" > "$timeout_flag"

                    # Graceful shutdown
                    kill -TERM "$pid" 2>/dev/null || true
                    sleep 2

                    # Force kill if still alive
                    if kill -0 "$pid" 2>/dev/null; then
                        kill -KILL "$pid" 2>/dev/null || true
                    fi
                fi
            fi
        } &
        timeout_pid=$!
    fi

    # ... existing Claude execution code ...

    # Cancel timeout if Claude completed
    if [[ -n "$timeout_pid" ]]; then
        if kill -0 "$timeout_pid" 2>/dev/null; then
            kill -TERM "$timeout_pid" 2>/dev/null || true
            wait "$timeout_pid" 2>/dev/null || true
        fi
    fi

    # Check timeout flag
    local timed_out=false
    if [[ -f "$timeout_flag" && -s "$timeout_flag" ]]; then
        timed_out=true
    fi

    # ... existing exit code handling ...

    # Add timeout handling
    if [[ "$timed_out" == true ]]; then
        spinner_fail "Execution timeout (${timeout_seconds}s)"
        return 3  # Timeout exit code
    fi

    # ... rest of existing exit code logic ...
}
```

### 2. Configuration Updates

**Add to .barfrc.example:**
```bash
# Execution timeout (seconds, 0 = disabled)
# Default: 3600 (1 hour)
# Set to 0 to disable timeout protection
CLAUDE_TIMEOUT_SECONDS=3600

# Enable/disable timeout protection
# Default: true
CLAUDE_TIMEOUT_ENABLED=true
```

### 3. Exit Code Handling in run_loop

**Update lines 268-312:**
```bash
run_claude_iteration "$model" "$prompt_file" "$log_file" || claude_result=$?

if [[ $claude_result -eq 1 ]]; then
    # Overflow detected
    # ... existing overflow handling ...

elif [[ $claude_result -eq 3 ]]; then
    # Timeout detected
    warn "Execution timeout exceeded (${CLAUDE_TIMEOUT_SECONDS}s)"

    # Decide: retry, abort, or escalate to faster model
    # Option 1: Abort (safest)
    warn "Aborting due to timeout"
    break

    # Option 2: Retry with faster model (haiku)
    # model="haiku"
    # warn "Retrying with faster model"
    # continue

elif [[ $claude_result -eq 2 ]]; then
    # Other error
    # ... existing error handling ...
else
    # Success
    # ... existing success handling ...
fi
```

### 4. Testing Strategy

**Unit tests needed:**
1. Timeout triggers after configured seconds
2. Timeout flag written correctly
3. SIGTERM delivered to Claude process
4. SIGKILL escalation after grace period
5. Exit code 3 returned on timeout
6. Timeout watchdog cleaned up on completion
7. Disabled timeout (0 or false) doesn't start watchdog

**Integration tests:**
1. Long-running Claude execution times out
2. Fast execution doesn't trigger timeout
3. Timeout during overflow handling
4. Multiple iterations with timeout
5. Timeout with dry-run mode

### 5. Documentation Updates

**Add to AGENTS.md (if relevant):**
```markdown
## Timeout Protection

Claude execution automatically times out after configured duration:
- Default: 3600 seconds (1 hour)
- Configure: CLAUDE_TIMEOUT_SECONDS in .barfrc
- Disable: Set CLAUDE_TIMEOUT_ENABLED=false

Timeout triggers:
- Graceful SIGTERM sent first
- SIGKILL after 2 second grace period
- Exit code 3 returned
```

**Add to README:**
```markdown
### Timeout Protection

Prevent runaway Claude executions:
- Configurable timeout (default 1 hour)
- Graceful shutdown on timeout
- Automatic cleanup
```

## Performance Impact

**Minimal overhead:**
- One additional background process (sleep)
- Two temp file operations (create flag, check flag)
- One additional signal (SIGTERM on timeout)

**Estimated impact:** <1ms per iteration (negligible).

## Monitoring and Debugging

**Log entries needed:**

1. **Timeout start:**
```bash
log_debug "Timeout watchdog started: ${timeout_seconds}s (PID: $timeout_pid)"
```

2. **Timeout trigger:**
```bash
log_warn "Execution timeout after ${timeout_seconds}s - sending SIGTERM to PID $pid"
```

3. **Grace period escalation:**
```bash
log_warn "Process still alive after grace period - sending SIGKILL"
```

4. **Timeout cancelled:**
```bash
log_debug "Execution completed before timeout - cancelling watchdog"
```

## Security Considerations

**1. PID File Security**
- Temp files created with mktemp (secure)
- No race condition exploitation possible
- Cleaned up via trap

**2. Signal Delivery**
- Only kills own child process (Claude)
- PID validated before kill (kill -0 check)
- No privilege escalation possible

**3. Timeout Configuration**
- User-controlled timeout value
- No injection risk (numeric validation implicit)
- Reasonable defaults prevent DoS

## Migration Path

**Phase 1: Basic timeout (minimal changes)**
- Add timeout watchdog
- Return exit code 3
- No run_loop integration

**Phase 2: Integrated handling (full implementation)**
- Add timeout handling to run_loop
- Configuration support
- User messaging

**Phase 3: Advanced features (future)**
- Last activity tracking (distinguish hang from slow)
- Progressive timeout warnings
- Timeout statistics in dashboard

**Recommended:** Implement all at once - changes are localized.

## Success Criteria

**Implementation complete when:**
1. Timeout triggers after configured duration
2. Claude process cleanly terminated (SIGTERM)
3. Exit code 3 returned to run_loop
4. Timeout watchdog cleaned up
5. All tests pass
6. Configuration documented
7. No race conditions in testing

**Verification:**
```bash
# Test timeout functionality
CLAUDE_TIMEOUT_SECONDS=5 barf build --issue=001 --max=1
# Should timeout after 5 seconds with "Execution timeout" message

# Test timeout disabled
CLAUDE_TIMEOUT_ENABLED=false barf build --issue=001 --max=1
# Should run without timeout
```

## Conclusion

**Feasibility:** HIGH - Existing architecture supports timeout with minimal changes.

**Complexity:** MEDIUM - Process management requires care but pattern proven.

**Risk:** MEDIUM - Race conditions possible but mitigatable with defensive checks.

**Effort:** ~3-4 hours implementation + 2-3 hours testing.

**Recommendation:** PROCEED with Option A (background timeout watchdog) approach.

**Critical success factors:**
1. Defensive PID checking (kill -0 before kill -TERM)
2. Timeout flag temp file for IPC
3. Proper trap-based cleanup
4. Grace period for SIGTERM → SIGKILL escalation
5. Clear exit code (3) for timeout distinction

**Next steps:**
1. Review this analysis with team
2. Write unit tests first (TDD)
3. Implement timeout watchdog
4. Add run_loop integration
5. Update documentation
6. Integration testing with long-running workloads

---

**Confidence Level:** HIGH - Analysis based on actual code review, existing patterns proven, risks identified and mitigatable.
