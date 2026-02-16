#!/usr/bin/env bats
# Dependency check exit reason tests

load '../helpers/test_helper'

setup() {
    setup_test_env
}

teardown() {
    cleanup_test_env
}

@test "require_command sets EXIT_REASON via die for missing command" {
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
