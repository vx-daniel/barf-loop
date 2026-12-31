#!/usr/bin/env bats
# Unit tests for lib/doctor.sh

load '../helpers/test_helper'

setup() {
    setup_test_env
    load_lib "doctor"

    # Create minimal environment
    mkdir -p "$TEST_TMPDIR/issues" "$TEST_TMPDIR/plans" "$TEST_TMPDIR/.logs"
    export ISSUES_DIR="$TEST_TMPDIR/issues"
    export PLAN_DIR="$TEST_TMPDIR/plans"
    export LOG_FILE="$TEST_TMPDIR/.logs/barf.log"

    # Stub 'claude' so dependency check passes in CI
    mkdir -p "$TEST_TMPDIR/bin"
    printf '#!/bin/sh\nexit 0\n' > "$TEST_TMPDIR/bin/claude"
    chmod +x "$TEST_TMPDIR/bin/claude"
    export PATH="$TEST_TMPDIR/bin:$PATH"
}

teardown() {
    cleanup_test_env
}

@test "barf doctor shows bash version check" {
    run run_health_check
    [[ "$output" == *"Checking Bash version"* ]]
}

@test "barf doctor succeeds with valid setup" {
    # Create valid .barfrc
    cat > "$TEST_TMPDIR/.barfrc" <<EOF
CONTEXT_USAGE_PERCENT=75
ISSUES_DIR="$TEST_TMPDIR/issues"
EOF

    # Run from test directory
    cd "$TEST_TMPDIR"
    run run_health_check

    # Should pass (warnings OK)
    [ "$status" -eq 0 ]
    [[ "$output" == *"All checks passed"* ]] || [[ "$output" == *"warning"* ]]
}

@test "barf doctor warns about missing .barfrc" {
    cd "$TEST_TMPDIR"
    run run_health_check

    [ "$status" -eq 0 ]  # Warnings don't fail
    [[ "$output" == *".barfrc"* ]]
    [[ "$output" == *"warning"* ]]
}

@test "barf doctor warns about missing directories" {
    cd "$TEST_TMPDIR"
    rm -rf "$TEST_TMPDIR/issues"

    run run_health_check

    [ "$status" -eq 0 ]  # Warnings don't fail
    [[ "$output" == *"Missing"* ]]
    [[ "$output" == *"warning"* ]]
}

@test "barf doctor warns about large log file" {
    cd "$TEST_TMPDIR"

    # Create 60MB log file
    dd if=/dev/zero of="$LOG_FILE" bs=1M count=60 2>/dev/null

    run run_health_check

    [ "$status" -eq 0 ]  # Warnings don't fail
    [[ "$output" == *">50MB"* ]]
}

@test "barf doctor detects .working files" {
    cd "$TEST_TMPDIR"

    # Create a .working file
    touch "$ISSUES_DIR/001.md.working"

    run run_health_check

    [ "$status" -eq 0 ]  # Warnings don't fail
    [[ "$output" == *".working"* ]]
    [[ "$output" == *"incomplete work"* ]]
}

@test "barf doctor returns 0 for warnings only" {
    cd "$TEST_TMPDIR"

    # Create scenario with only warnings (missing .barfrc)
    run run_health_check

    # Should succeed with warnings
    [ "$status" -eq 0 ]
    [[ "$output" == *"warning"* ]]
}

@test "barf doctor checks dependencies" {
    run run_health_check
    [[ "$output" == *"Checking dependencies"* ]]
}

@test "barf doctor checks configuration" {
    run run_health_check
    [[ "$output" == *"Checking .barfrc"* ]]
}

@test "barf doctor checks directories" {
    run run_health_check
    [[ "$output" == *"Checking directories"* ]]
}

@test "barf doctor checks log file" {
    run run_health_check
    [[ "$output" == *"Checking log file"* ]]
}

@test "barf doctor checks for incomplete work" {
    run run_health_check
    [[ "$output" == *"Checking for incomplete work"* ]]
}

@test "barf doctor shows summary" {
    run run_health_check
    [[ "$output" == *"=== Summary ==="* ]]
}

@test "barf doctor detects missing required vars in .barfrc" {
    cd "$TEST_TMPDIR"

    # Create .barfrc without required vars
    cat > "$TEST_TMPDIR/.barfrc" <<EOF
# Empty config
LOG_LEVEL=DEBUG
EOF

    run run_health_check

    # Should report error and fail
    [[ "$output" == *"Configuration invalid"* ]]
    [[ "$output" == *"error"* ]]
    [ "$status" -eq 1 ]
}

@test "barf doctor handles no log file gracefully" {
    cd "$TEST_TMPDIR"
    rm -f "$LOG_FILE"

    run run_health_check

    [ "$status" -eq 0 ]
    [[ "$output" == *"No log file"* ]]
}
