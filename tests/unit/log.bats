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

# Log rotation tests
@test "rotate_log_if_needed does nothing for small files" {
    echo "small log" > "$LOG_FILE"
    export MAX_LOG_SIZE=10485760

    rotate_log_if_needed "$LOG_FILE"

    # Original file should still exist, no rotated files
    assert_file_exists "$LOG_FILE"
    [ ! -f "${LOG_FILE}.1" ]
}

@test "rotate_log_if_needed does nothing for nonexistent files" {
    export MAX_LOG_SIZE=1000

    rotate_log_if_needed "$LOG_FILE"

    # Should not create any files
    [ ! -f "$LOG_FILE" ]
    [ ! -f "${LOG_FILE}.1" ]
}

@test "rotate_log_if_needed rotates large files" {
    # Create a file larger than max size
    export MAX_LOG_SIZE=1000
    dd if=/dev/zero of="$LOG_FILE" bs=1 count=2000 2>/dev/null

    rotate_log_if_needed "$LOG_FILE"

    # Should have rotated to .1 and created new empty file
    assert_file_exists "$LOG_FILE"
    assert_file_exists "${LOG_FILE}.1"

    # New file should be empty (just touch)
    [ ! -s "$LOG_FILE" ]

    # Rotated file should have content
    [ -s "${LOG_FILE}.1" ]
}

@test "rotate_log_if_needed shifts existing rotated files" {
    export MAX_LOG_SIZE=100
    export MAX_LOG_FILES=5

    # Create initial log and rotated files
    echo "current" > "$LOG_FILE"
    echo "old1" > "${LOG_FILE}.1"
    echo "old2" > "${LOG_FILE}.2"

    # Make current file large enough to trigger rotation
    dd if=/dev/zero of="$LOG_FILE" bs=1 count=200 2>/dev/null

    rotate_log_if_needed "$LOG_FILE"

    # Check shifting occurred
    assert_file_exists "${LOG_FILE}.1"
    assert_file_exists "${LOG_FILE}.2"
    assert_file_exists "${LOG_FILE}.3"

    # .2 should now contain what was in .1
    grep -q "old1" "${LOG_FILE}.2"

    # .3 should contain what was in .2
    grep -q "old2" "${LOG_FILE}.3"
}

@test "rotate_log_if_needed removes oldest when max reached" {
    export MAX_LOG_SIZE=100
    export MAX_LOG_FILES=3

    # Create max number of rotated files
    dd if=/dev/zero of="$LOG_FILE" bs=1 count=200 2>/dev/null
    echo "file1" > "${LOG_FILE}.1"
    echo "file2" > "${LOG_FILE}.2"
    echo "file3" > "${LOG_FILE}.3"

    rotate_log_if_needed "$LOG_FILE"

    # .3 (old oldest) should be removed
    # New .3 should exist (old .2 shifted)
    assert_file_exists "${LOG_FILE}.3"
    grep -q "file2" "${LOG_FILE}.3"

    # Should not have .4
    [ ! -f "${LOG_FILE}.4" ]
}

@test "rotate_log_if_needed uses custom max_size" {
    # Create a 500 byte file
    dd if=/dev/zero of="$LOG_FILE" bs=1 count=500 2>/dev/null

    # Set max to 1000 - should not rotate
    export MAX_LOG_SIZE=1000
    rotate_log_if_needed "$LOG_FILE"
    [ ! -f "${LOG_FILE}.1" ]

    # Set max to 100 - should rotate
    export MAX_LOG_SIZE=100
    rotate_log_if_needed "$LOG_FILE"
    assert_file_exists "${LOG_FILE}.1"
}
