#!/usr/bin/env bats
# Signal trap tests for exit reason capture

load '../helpers/test_helper'

setup() {
    setup_test_env
}

teardown() {
    cleanup_test_env
}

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
    # Background bash ignores SIGINT; write a script and run via setsid --wait
    cat > "$TEST_TMPDIR/int_test.sh" <<INNERSCRIPT
#!/bin/bash
source '$LIB_DIR/errors.sh'
source '$LIB_DIR/log.sh'
export LOG_FILE='$TEST_TMPDIR/barf.log'
kill -INT \$\$
sleep 1
INNERSCRIPT
    chmod +x "$TEST_TMPDIR/int_test.sh"

    setsid --wait "$TEST_TMPDIR/int_test.sh" 2>/dev/null || true

    [ -f "$TEST_TMPDIR/exit_reason.log" ]
    assert_file_contains "$TEST_TMPDIR/exit_reason.log" "signal=INT"
}
