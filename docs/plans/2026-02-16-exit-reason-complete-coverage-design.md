# Exit Reason Capture — Complete Coverage

## Problem

The initial exit reason implementation covers `die()` paths and 4 explicit exit points, but 5 exit paths remain uncovered. Unexpected exits (signals, `set -e`) produce no stack trace, making bugs hard to diagnose. Signal-based kills are indistinguishable from intentional exits.

## Design

### 1. Enhanced `on_exit()` handler (errors.sh)

**Stack trace capture:** Walk `FUNCNAME[]`/`BASH_SOURCE[]`/`BASH_LINENO[]` to produce a trace string. Since `set -e` clears the stack before EXIT fires, an ERR trap snapshots the stack into `_EXIT_STACK` first.

**Signal traps:** SIGTERM, SIGINT, SIGHUP set `EXIT_REASON="Killed by SIGxxx"` before EXIT fires.

**Updated exit_reason.log format:**
```
timestamp=2026-02-16T14:30:00+00:00
exit_code=3
reason=Issue 001 not found
signal=none
stack_trace=die():errors.sh:72 > run_loop():barf:593 > main():barf:953
issue_id=001
mode=build
iteration=2
```

### 2. Patch 5 uncovered exit paths

| Location | Fix |
|----------|-----|
| `src/barf:~277` (timeout) | `EXIT_REASON="Claude timed out after ${timeout_min}m on issue $ISSUE_ID"` |
| `src/barf:~886` (invalid ID) | `EXIT_REASON="Invalid issue ID: $ISSUE_ID"` before exit |
| `src/barf:~829` (doctor) | Capture health check last line into EXIT_REASON |
| `src/barf:~95` (invalid mode) | `EXIT_REASON="Invalid mode: $MODE"` before exit |
| `core.sh:~29,58` (deps) | Convert raw `exit` to `die()` calls |

### 3. New tests (~6 tests)

- Signal handling: SIGTERM/SIGINT set EXIT_REASON
- Stack trace: `stack_trace=` field present in exit_reason.log
- ERR trap: `set -e` failures produce a stack trace
- Timeout path: timeout-specific reason captured
- Invalid mode: produces "Invalid mode" in exit_reason.log
- Invalid issue ID: produces "Invalid issue ID" in exit_reason.log

## Files to modify

- `src/lib/errors.sh` — on_exit(), ERR trap, signal traps
- `src/barf` — 5 exit points
- `src/lib/core.sh` — convert 2 raw exits to die()
- `tests/unit/exit_reason.bats` — 6 new tests
