# Exit Reason Complete Coverage — Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Make every exit path in barf produce a diagnostic exit_reason.log with stack trace, signal info, and human-readable reason.

**Architecture:** Enhance the existing `on_exit()` trap in `errors.sh` with ERR trap stack snapshots and signal traps. Patch 5 uncovered exit paths in `src/barf` and `src/lib/core.sh`. TDD throughout.

**Tech Stack:** Bash 4.0+, BATS testing framework

---

### Task 1: ERR trap stack snapshot

**Files:**
- Modify: `src/lib/errors.sh:16-56`
- Test: `tests/unit/exit_reason.bats`

**Step 1: Write the failing test**

Add to `tests/unit/exit_reason.bats`:

```bash
# ==================== ERR trap and stack trace ====================

@test "ERR trap captures stack trace on set -e failure" {
    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$TEST_TMPDIR/barf.log'
        inner() { false; }
        outer() { inner; }
        outer
    "
    [ "$status" -ne 0 ]
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "stack_trace="
    # Stack trace should not be empty
    run bash -c "source '$TEST_TMPDIR/exit_reason.log'; [ -n \"\$stack_trace\" ]"
    [ "$status" -eq 0 ]
}
```

**Step 2: Run test to verify it fails**

Run: `bats tests/unit/exit_reason.bats --filter "ERR trap"`
Expected: FAIL — `stack_trace=` field doesn't exist yet

**Step 3: Write minimal implementation**

In `src/lib/errors.sh`, add after line 16 (`EXIT_REASON=""`):

```bash
# Stack trace snapshot — ERR trap captures before set -e clears it
_EXIT_STACK=""
_EXIT_SIGNAL=""

_on_err() {
    local i stack=""
    for ((i=1; i<${#FUNCNAME[@]}; i++)); do
        [[ -n "$stack" ]] && stack+=" > "
        stack+="${FUNCNAME[$i]}():${BASH_SOURCE[$i]##*/}:${BASH_LINENO[$((i-1))]}"
    done
    _EXIT_STACK="$stack"
}
trap _on_err ERR
```

Then update `on_exit()` to include `stack_trace` and `signal` in the output. Replace the `cat > ... <<EOF` block:

```bash
on_exit() {
    local exit_code=$?
    local reason="${EXIT_REASON}"

    # Default reason from exit code if not explicitly set
    if [[ -z "$reason" ]]; then
        case $exit_code in
            0) return ;; # Silent on clean success
            1) reason="General error" ;;
            2) reason="Invalid usage" ;;
            3) reason="Issue not found" ;;
            4) reason="Tests failed" ;;
            5) reason="Context overflow" ;;
            6) reason="Missing dependency" ;;
            7) reason="Lock conflict" ;;
            *) reason="Unknown error (code: $exit_code)" ;;
        esac
    fi

    # Build stack trace — use ERR snapshot if available, else live stack
    local stack="${_EXIT_STACK}"
    if [[ -z "$stack" ]]; then
        local i
        for ((i=1; i<${#FUNCNAME[@]}; i++)); do
            [[ -n "$stack" ]] && stack+=" > "
            stack+="${FUNCNAME[$i]}():${BASH_SOURCE[$i]##*/}:${BASH_LINENO[$((i-1))]}"
        done
    fi

    # Log if log_info is available (errors.sh loads before log.sh)
    if type -t log_info &>/dev/null; then
        log_info "Exit: code=$exit_code reason=\"$reason\" signal=${_EXIT_SIGNAL:-none}"
    fi

    # Write machine-readable exit reason for CI/automation
    local log_dir
    log_dir="$(dirname "${LOG_FILE:-.logs/barf.log}")"
    mkdir -p "$log_dir" 2>/dev/null || true
    cat > "$log_dir/exit_reason.log" <<EOF
timestamp=$(date -Iseconds 2>/dev/null || date '+%Y-%m-%dT%H:%M:%S')
exit_code=$exit_code
reason=$reason
signal=${_EXIT_SIGNAL:-none}
stack_trace=$stack
issue_id=${ISSUE_ID:-none}
mode=${MODE:-none}
iteration=${BARF_ITERATION:-0}
EOF
}
trap on_exit EXIT
```

**Step 4: Run test to verify it passes**

Run: `bats tests/unit/exit_reason.bats --filter "ERR trap"`
Expected: PASS

**Step 5: Run all exit_reason tests for regression**

Run: `bats tests/unit/exit_reason.bats`
Expected: All 11 tests pass (10 existing + 1 new)

**Step 6: Commit**

```bash
git add src/lib/errors.sh tests/unit/exit_reason.bats
git commit -m "feat: add ERR trap stack snapshot to exit_reason.log"
```

---

### Task 2: Signal traps (SIGTERM, SIGINT, SIGHUP)

**Files:**
- Modify: `src/lib/errors.sh`
- Test: `tests/unit/exit_reason.bats`

**Step 1: Write the failing test**

```bash
@test "SIGTERM sets signal field in exit_reason.log" {
    bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$TEST_TMPDIR/barf.log'
        kill -TERM \$\$
        sleep 1
    " &
    local pid=$!
    wait "$pid" 2>/dev/null || true

    [ -f "$TEST_TMPDIR/exit_reason.log" ]
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "signal=TERM"
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "reason=Killed by SIGTERM"
}

@test "SIGINT sets signal field in exit_reason.log" {
    bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$TEST_TMPDIR/barf.log'
        kill -INT \$\$
        sleep 1
    " &
    local pid=$!
    wait "$pid" 2>/dev/null || true

    [ -f "$TEST_TMPDIR/exit_reason.log" ]
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "signal=INT"
}
```

**Step 2: Run tests to verify they fail**

Run: `bats tests/unit/exit_reason.bats --filter "SIG"`
Expected: FAIL — signal field shows "none"

**Step 3: Write minimal implementation**

In `src/lib/errors.sh`, add after the `trap _on_err ERR` line:

```bash
# Signal traps — record which signal killed us before EXIT fires
_on_signal() {
    local sig="$1"
    _EXIT_SIGNAL="$sig"
    EXIT_REASON="Killed by SIG${sig}"
    exit $((128 + $(kill -l "$sig" 2>/dev/null || echo 15)))
}
trap '_on_signal TERM' TERM
trap '_on_signal INT' INT
trap '_on_signal HUP' HUP
```

**Step 4: Run tests to verify they pass**

Run: `bats tests/unit/exit_reason.bats --filter "SIG"`
Expected: PASS

**Step 5: Run all exit_reason tests for regression**

Run: `bats tests/unit/exit_reason.bats`
Expected: All 13 tests pass

**Step 6: Commit**

```bash
git add src/lib/errors.sh tests/unit/exit_reason.bats
git commit -m "feat: add signal traps (TERM/INT/HUP) to exit reason capture"
```

---

### Task 3: Patch uncovered exit paths in core.sh

**Files:**
- Modify: `src/lib/core.sh:24-60`
- Test: `tests/unit/exit_reason.bats`

**Step 1: Write the failing tests**

```bash
# ==================== Dependency check exit paths ====================

@test "check_bash_version uses die on old bash" {
    # We can't actually run with old bash, but we can test require_command
    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/constants.sh'
        source '$LIB_DIR/log.sh'
        source '$LIB_DIR/core.sh'
        export LOG_FILE='$TEST_TMPDIR/barf.log'
        require_command 'nonexistent_cmd_xyz_12345'
    "
    [ "$status" -eq 6 ]
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "reason=Required command not found: nonexistent_cmd_xyz_12345"
}
```

**Step 2: Run test to verify it fails**

Run: `bats tests/unit/exit_reason.bats --filter "check_bash_version\|require_command"`
Expected: FAIL — exit_reason.log has generic "Missing dependency" instead of specific message

**Step 3: Write minimal implementation**

In `src/lib/core.sh`, replace `check_bash_version()` (lines 24-31):

```bash
check_bash_version() {
    if ((BASH_VERSINFO[0] < MIN_BASH_MAJOR_VERSION)); then
        die "$EXIT_MISSING_DEPENDENCY" "Bash 4.0+ required (current: $BASH_VERSION)"
    fi
}
```

Replace `require_command()` (lines 53-60):

```bash
require_command() {
    local cmd="$1"

    if ! command -v "$cmd" &>/dev/null; then
        error_missing_dependency "$cmd"
        die "$EXIT_MISSING_DEPENDENCY" "Required command not found: $cmd"
    fi
}
```

**Step 4: Run test to verify it passes**

Run: `bats tests/unit/exit_reason.bats --filter "require_command"`
Expected: PASS

**Step 5: Run full test suite for regression**

Run: `bats tests/unit/`
Expected: 397+ tests pass (same pre-existing failure in doctor test only)

**Step 6: Commit**

```bash
git add src/lib/core.sh tests/unit/exit_reason.bats
git commit -m "fix: use die() in dependency checks for exit reason capture"
```

---

### Task 4: Patch uncovered exit paths in src/barf

**Files:**
- Modify: `src/barf:95,277-298,829,886`
- Test: `tests/unit/exit_reason.bats`

**Step 1: Write the failing tests**

```bash
# ==================== Uncovered exit paths in src/barf ====================

@test "invalid mode sets EXIT_REASON" {
    run "$BARF_ROOT/src/barf" invalidmode 2>/dev/null
    [ "$status" -eq 2 ]
    [ -f ".logs/exit_reason.log" ]
    assert_file_contains ".logs/exit_reason.log" "reason=Invalid mode: invalidmode"
}

@test "invalid issue ID sets EXIT_REASON" {
    # Need a valid .barfrc for this test
    cd "$TEST_TMPDIR"
    setup_test_barfrc
    mkdir -p issues .logs
    run "$BARF_ROOT/src/barf" build --issue='../etc/passwd' 2>/dev/null
    [ "$status" -eq 2 ]
    [ -f ".logs/exit_reason.log" ]
    assert_file_contains ".logs/exit_reason.log" "reason=Invalid issue ID"
}
```

**Step 2: Run tests to verify they fail**

Run: `bats tests/unit/exit_reason.bats --filter "invalid mode\|invalid issue"`
Expected: FAIL — no EXIT_REASON set for these paths

**Step 3: Write minimal implementation**

In `src/barf`, at line ~95 (invalid mode):

```bash
    if ! echo "$VALID_MODES" | grep -qw "$MODE"; then
        error_invalid_mode "$MODE"
        EXIT_REASON="Invalid mode: $MODE"
        exit "$EXIT_INVALID_USAGE"
    fi
```

At line ~277-298 (timeout in `run_claude_iteration`), add before `return 2`:

```bash
        EXIT_REASON="Claude timed out after ${timeout_min}m on issue ${ISSUE_ID:-unknown}"
        return 2
```

At line ~829 (doctor mode), replace `exit "$?"`:

```bash
        local health_exit=0
        run_health_check || health_exit=$?
        if [[ $health_exit -ne 0 ]]; then
            EXIT_REASON="Health check failed (code: $health_exit)"
        fi
        exit "$health_exit"
```

At line ~886 (invalid issue ID), replace `validate_issue_id "$ISSUE_ID" || exit "$EXIT_INVALID_USAGE"`:

```bash
        if ! validate_issue_id "$ISSUE_ID"; then
            EXIT_REASON="Invalid issue ID: $ISSUE_ID"
            exit "$EXIT_INVALID_USAGE"
        fi
```

**Step 4: Run tests to verify they pass**

Run: `bats tests/unit/exit_reason.bats --filter "invalid mode\|invalid issue"`
Expected: PASS

**Step 5: Run full test suite for regression**

Run: `bats tests/unit/`
Expected: 397+ tests pass

**Step 6: Commit**

```bash
git add src/barf tests/unit/exit_reason.bats
git commit -m "fix: set EXIT_REASON at all uncovered exit paths in barf"
```

---

### Task 5: Final verification

**Step 1: Run full test suite**

Run: `bats tests/unit/`
Expected: All tests pass (except pre-existing doctor .working test)

**Step 2: Manual smoke tests**

```bash
# Clean success — no exit_reason.log
rm -f .logs/exit_reason.log
./src/barf --help
[ ! -f .logs/exit_reason.log ] && echo "PASS: no log on clean exit"

# Invalid mode — produces log with reason + stack
rm -f .logs/exit_reason.log
./src/barf invalidmode 2>/dev/null; true
cat .logs/exit_reason.log
# Verify: reason=Invalid mode: invalidmode, stack_trace is populated, signal=none

# Invalid issue — produces log
rm -f .logs/exit_reason.log
./src/barf build --issue='../foo' 2>/dev/null; true
cat .logs/exit_reason.log
# Verify: reason=Invalid issue ID: ../foo
```

**Step 3: Verify exit_reason.log is still sourceable**

```bash
source .logs/exit_reason.log
echo "Exit code: $exit_code, Reason: $reason, Signal: $signal, Stack: $stack_trace"
```

**Step 4: Commit any fixups if needed**

---

## Summary of changes by file

| File | Changes |
|------|---------|
| `src/lib/errors.sh` | Add `_EXIT_STACK`, `_EXIT_SIGNAL`, `_on_err` ERR trap, `_on_signal` signal traps. Update `on_exit()` with stack trace + signal fields |
| `src/lib/core.sh` | Convert `check_bash_version` and `require_command` from raw `exit` to `die()` |
| `src/barf` | Set `EXIT_REASON` at 4 uncovered exit points (invalid mode, timeout, doctor, invalid issue ID) |
| `tests/unit/exit_reason.bats` | Add ~6 new tests: ERR trap stack, SIGTERM, SIGINT, require_command, invalid mode, invalid issue ID |
