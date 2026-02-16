# Plan: Capture Exit Reasons

## Context

The script has 14+ exit points (die(), explicit exit, signals, loop breaks) but no unified mechanism to record **why** it exited. Exit codes are defined but the human-readable reason is lost. This makes debugging and CI integration harder than it needs to be.

## Approach: Global EXIT trap + EXIT_REASON variable

A single EXIT trap inspects the exit code and a global `EXIT_REASON` string to log a structured exit record. `die()` sets `EXIT_REASON` automatically; other exit points set it explicitly.

### Load order issue

`errors.sh` (line 32) loads before `log.sh` (line 34). The trap handler must gracefully handle `log_info` not existing yet (early exits during sourcing). Solution: check if `log_info` is a function before calling it.

## File Changes

### 1. `src/lib/errors.sh` — Core infrastructure (~30 new lines, ~3 modified)

**Add after exit code definitions (after line 13):**
- `EXIT_REASON=""` global variable
- `on_exit()` trap handler:
  - Reads `$?` for exit code
  - Falls back to code-based default reason if `EXIT_REASON` is empty
  - Writes `.logs/exit_reason.log` (key=value format: timestamp, exit_code, reason, issue_id, mode, iteration)
  - Calls `log_info` if available (guard with `type -t log_info`)
  - Skips writing for `EXIT_SUCCESS` when no explicit reason set (don't clutter logs on normal help/version exits)
- `trap on_exit EXIT` installed immediately

**Modify `die()` (lines 20-32):**
- Add `EXIT_REASON="$message"` before `exit "$code"`

### 2. `src/barf` — Set EXIT_REASON at key exit points (~10 lines across 5 locations)

| Line | Current | Add |
|------|---------|-----|
| ~877 | `exit "$EXIT_ISSUE_NOT_FOUND"` (no issues) | `EXIT_REASON="No issues available for mode: $MODE"` |
| ~890 | `exit "$EXIT_ISSUE_NOT_FOUND"` (file missing) | `EXIT_REASON="Issue $ISSUE_ID not found"` |
| ~593 | `break` (claude failed) | `EXIT_REASON="Claude execution failed on issue $ISSUE_ID iteration $iteration"` |
| ~924 | `break` (plan state wrong) | `EXIT_REASON="Issue $ISSUE_ID not marked PLANNED"` |

Note: `die()` calls already capture reason via message parameter — no changes needed for those.

### 3. `tests/unit/exit_reason.bats` — New test file (~50 lines)

- `on_exit creates exit_reason.log on non-zero exit`
- `exit_reason.log contains correct fields`
- `die() sets EXIT_REASON`
- `default reason provided for standard exit codes`
- `no exit_reason.log on clean EXIT_SUCCESS`

## exit_reason.log Format

```
timestamp=2026-02-16T14:30:00+00:00
exit_code=3
reason=Issue 001 not found
issue_id=001
mode=build
iteration=2
```

Sourceable by bash (`source .logs/exit_reason.log`) for CI scripts.

## Verification

1. `bats tests/unit/exit_reason.bats` — unit tests pass
2. `barf build --issue=999` — produces `.logs/exit_reason.log` with code 3
3. `barf --help` — no exit_reason.log created (clean exit)
4. `barf build --issue=001` with timeout — exit_reason.log shows timeout reason
5. Existing tests still pass: `bats tests/unit/`
