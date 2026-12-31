#!/usr/bin/env bats
# ERR trap stack trace tests

load '../helpers/test_helper'

setup() {
    setup_test_env
}

teardown() {
    cleanup_test_env
}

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
    local stack_val
    stack_val="$(grep '^stack_trace=' "$TEST_TMPDIR/exit_reason.log" | cut -d= -f2-)"
    [ -n "$stack_val" ]
}
