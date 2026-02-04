#!/usr/bin/env bats
# Unit tests for lib/log.sh

load '../helpers/test_helper'

setup() {
    setup_test_env
    load_lib "log"
}

teardown() {
    cleanup_test_env
}

# Log level constants
@test "LOG_LEVELS contains DEBUG=0" {
    [ "${LOG_LEVELS[DEBUG]}" -eq 0 ]
}

@test "LOG_LEVELS contains INFO=1" {
    [ "${LOG_LEVELS[INFO]}" -eq 1 ]
}

@test "LOG_LEVELS contains WARN=2" {
    [ "${LOG_LEVELS[WARN]}" -eq 2 ]
}

@test "LOG_LEVELS contains ERROR=3" {
    [ "${LOG_LEVELS[ERROR]}" -eq 3 ]
}

# log() function
@test "log writes to LOG_FILE" {
    log INFO "test message"
    assert_file_exists "$LOG_FILE"
    assert_file_contains "$LOG_FILE" "test message"
}

@test "log includes timestamp" {
    log INFO "timestamped"
    # Pattern: [YYYY-MM-DD HH:MM:SS]
    grep -qE '\[[0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}\]' "$LOG_FILE"
}

@test "log includes level" {
    log WARN "warning message"
    assert_file_contains "$LOG_FILE" "[WARN]"
}

@test "log respects LOG_LEVEL filter" {
    export LOG_LEVEL="WARN"
    log DEBUG "should not appear"
    log INFO "should not appear"
    log WARN "should appear"

    ! grep -q "should not appear" "$LOG_FILE"
    grep -q "should appear" "$LOG_FILE"
}

@test "log ERROR also outputs to stderr" {
    run bash -c "source '$LIB_DIR/log.sh'; export LOG_FILE='$LOG_FILE'; log ERROR 'stderr test' 2>&1"
    [[ "$output" == *"stderr test"* ]]
}

@test "log DEBUG hidden by default" {
    export LOG_LEVEL="INFO"
    log DEBUG "hidden debug"
    ! grep -q "hidden debug" "$LOG_FILE" 2>/dev/null || [ ! -f "$LOG_FILE" ]
}

# Convenience functions
@test "log_debug calls log with DEBUG level" {
    export LOG_LEVEL="DEBUG"
    log_debug "debug message"
    assert_file_contains "$LOG_FILE" "[DEBUG]"
    assert_file_contains "$LOG_FILE" "debug message"
}

@test "log_info calls log with INFO level" {
    log_info "info message"
    assert_file_contains "$LOG_FILE" "[INFO]"
    assert_file_contains "$LOG_FILE" "info message"
}

@test "log_warn calls log with WARN level" {
    log_warn "warn message"
    assert_file_contains "$LOG_FILE" "[WARN]"
    assert_file_contains "$LOG_FILE" "warn message"
}

@test "log_error calls log with ERROR level" {
    run bash -c "source '$LIB_DIR/log.sh'; export LOG_FILE='$LOG_FILE'; log_error 'error message' 2>&1"
    assert_file_contains "$LOG_FILE" "[ERROR]"
    assert_file_contains "$LOG_FILE" "error message"
}

# Log file creation
@test "log creates LOG_FILE directory if missing" {
    export LOG_FILE="$TEST_TMPDIR/subdir/nested/barf.log"
    log INFO "nested log"
    assert_file_exists "$LOG_FILE"
}

@test "log handles empty message" {
    log INFO ""
    assert_file_exists "$LOG_FILE"
}

@test "log handles special characters" {
    log INFO 'Special: $var "quoted" `backtick`'
    assert_file_contains "$LOG_FILE" 'Special:'
}
