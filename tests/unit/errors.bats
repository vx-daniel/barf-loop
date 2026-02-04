#!/usr/bin/env bats
# Unit tests for lib/errors.sh

load '../helpers/test_helper'

setup() {
    setup_test_env
    load_lib "errors"
}

teardown() {
    cleanup_test_env
}

# Exit code constants
@test "EXIT_SUCCESS equals 0" {
    [ "$EXIT_SUCCESS" -eq 0 ]
}

@test "EXIT_GENERAL_ERROR equals 1" {
    [ "$EXIT_GENERAL_ERROR" -eq 1 ]
}

@test "EXIT_INVALID_USAGE equals 2" {
    [ "$EXIT_INVALID_USAGE" -eq 2 ]
}

@test "EXIT_ISSUE_NOT_FOUND equals 3" {
    [ "$EXIT_ISSUE_NOT_FOUND" -eq 3 ]
}

@test "EXIT_TESTS_FAILED equals 4" {
    [ "$EXIT_TESTS_FAILED" -eq 4 ]
}

@test "EXIT_CONTEXT_OVERFLOW equals 5" {
    [ "$EXIT_CONTEXT_OVERFLOW" -eq 5 ]
}

@test "EXIT_MISSING_DEPENDENCY equals 6" {
    [ "$EXIT_MISSING_DEPENDENCY" -eq 6 ]
}

# die() function
@test "die exits with provided code" {
    run bash -c "source '$LIB_DIR/errors.sh'; die 42 'test message'"
    [ "$status" -eq 42 ]
}

@test "die outputs message to stderr" {
    run bash -c "source '$LIB_DIR/errors.sh'; die 1 'error message' 2>&1"
    [[ "$output" == *"error message"* ]]
}

@test "die uses EXIT_GENERAL_ERROR as default code" {
    run bash -c "source '$LIB_DIR/errors.sh'; die '' 'test'"
    [ "$status" -eq 1 ]
}

@test "die formats multiline messages" {
    run bash -c "source '$LIB_DIR/errors.sh'; die 1 'line1
line2
line3' 2>&1"
    [[ "$output" == *"line1"* ]]
    [[ "$output" == *"line2"* ]]
    [[ "$output" == *"line3"* ]]
}

# Error message helpers
@test "error_issue_not_found provides actionable message" {
    run bash -c "source '$LIB_DIR/errors.sh'; error_issue_not_found '001' 2>&1"
    [[ "$output" == *"001"* ]]
    [[ "$output" == *"issues/"* ]]
}

@test "error_invalid_mode lists valid modes" {
    run bash -c "source '$LIB_DIR/errors.sh'; error_invalid_mode 'badmode' 2>&1"
    [[ "$output" == *"badmode"* ]]
    [[ "$output" == *"plan"* ]]
    [[ "$output" == *"build"* ]]
    [[ "$output" == *"status"* ]]
}

@test "error_missing_dependency suggests install commands" {
    run bash -c "source '$LIB_DIR/errors.sh'; error_missing_dependency 'jq' 2>&1"
    [[ "$output" == *"jq"* ]]
    [[ "$output" == *"brew install"* ]] || [[ "$output" == *"apt install"* ]]
}
