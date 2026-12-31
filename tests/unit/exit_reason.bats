#!/usr/bin/env bats
# Exit reason tracking tests
# NOTE: Do NOT load_lib "errors" in setup — its traps break bats

load '../helpers/test_helper'

setup() {
    setup_test_env
}

teardown() {
    cleanup_test_env
}

# ==================== EXIT_REASON variable ====================

@test "EXIT_REASON is initialized empty" {
    run bash -c "source '$LIB_DIR/errors.sh'; echo \"\$EXIT_REASON\""
    [ "$status" -eq 0 ]
    [ -z "$output" ]
}

# ==================== on_exit handler ====================

@test "on_exit creates exit_reason.log on non-zero exit" {
    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$TEST_TMPDIR/barf.log'
        exit 1
    "
    [ -f "$TEST_TMPDIR/exit_reason.log" ]
}

@test "on_exit skips exit_reason.log on clean success" {
    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$TEST_TMPDIR/barf.log'
        exit 0
    "
    [ ! -f "$TEST_TMPDIR/exit_reason.log" ]
}

@test "on_exit writes exit_reason.log with explicit reason on success" {
    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$TEST_TMPDIR/barf.log'
        EXIT_REASON='Batch complete: 3 issues processed'
        exit 0
    "
    [ -f "$TEST_TMPDIR/exit_reason.log" ]
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "exit_code=0"
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "Batch complete: 3 issues processed"
}

@test "exit_reason.log contains all required fields" {
    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$TEST_TMPDIR/barf.log'
        export ISSUE_ID=042
        export MODE=build
        export BARF_ITERATION=3
        EXIT_REASON='Test reason'
        exit 1
    "
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "timestamp="
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "exit_code=1"
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "Test reason"
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "issue_id="
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "mode="
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "iteration=3"
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "signal="
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "stack_trace="
}

@test "on_exit provides default reason for known exit codes" {
    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$TEST_TMPDIR/barf.log'
        exit 3
    "
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "Issue not found"
}

@test "on_exit provides default reason for unknown exit codes" {
    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$TEST_TMPDIR/barf.log'
        exit 42
    "
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "Unknown error (code: 42)"
}

# ==================== die() integration ====================

@test "die sets EXIT_REASON from message" {
    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$TEST_TMPDIR/barf.log'
        die 3 'Issue 099 not found'
    "
    [ "$status" -eq 3 ]
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "Issue 099 not found"
}

@test "die with string-only arg sets EXIT_REASON" {
    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$TEST_TMPDIR/barf.log'
        die 'Something broke'
    "
    [ "$status" -eq 1 ]
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "Something broke"
}

# ==================== exit_reason.log is sourceable ====================

@test "exit_reason.log is sourceable by bash" {
    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$TEST_TMPDIR/barf.log'
        EXIT_REASON='CI test'
        exit 4
    "

    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "exit_code=4"
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "CI test"

    # Verify it sources without error
    run bash -c "source '$TEST_TMPDIR/exit_reason.log'"
    [ "$status" -eq 0 ]
}
