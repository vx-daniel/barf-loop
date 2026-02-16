#!/usr/bin/env bats
# Unit tests for lib/core.sh

load '../helpers/test_helper'

setup() {
    setup_test_env
    # NOTE: Do NOT load_lib "errors" or "log" in setup — their traps break bats
    load_lib "constants"
    load_lib "core"
}

teardown() {
    cleanup_test_env
}

# Bash version check
@test "check_bash_version succeeds on bash 4+" {
    # We're running in bash 4+, so this should pass
    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        source '$LIB_DIR/constants.sh'
        source '$LIB_DIR/core.sh'
        export LOG_FILE='$LOG_FILE'
        check_bash_version
    "
    [ "$status" -eq 0 ]
}

@test "check_bash_version fails when MIN_BASH_MAJOR_VERSION exceeds current" {
    # Set min version higher than any current bash to trigger failure
    run bash -c '
        source "'"$LIB_DIR"'/errors.sh"
        source "'"$LIB_DIR"'/log.sh"
        MIN_BASH_MAJOR_VERSION=99
        source "'"$LIB_DIR"'/core.sh"
        check_bash_version
    '
    [ "$status" -ne 0 ]
    [[ "$output" == *"Bash 4.0+ required"* ]]
}

# require_command
@test "require_command succeeds for existing command" {
    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        source '$LIB_DIR/constants.sh'
        source '$LIB_DIR/core.sh'
        export LOG_FILE='$LOG_FILE'
        require_command 'bash'
    "
    [ "$status" -eq 0 ]
}

@test "require_command fails for missing command" {
    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        source '$LIB_DIR/constants.sh'
        source '$LIB_DIR/core.sh'
        export LOG_FILE='$LOG_FILE'
        require_command 'nonexistent_command_12345'
    "
    [ "$status" -ne 0 ]
}

@test "require_command error includes command name" {
    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        source '$LIB_DIR/constants.sh'
        source '$LIB_DIR/core.sh'
        export LOG_FILE='$LOG_FILE'
        require_command 'nonexistent_cmd'
    "
    [[ "$output" == *"nonexistent_cmd"* ]]
}

@test "require_command error suggests install" {
    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        source '$LIB_DIR/constants.sh'
        source '$LIB_DIR/core.sh'
        export LOG_FILE='$LOG_FILE'
        require_command 'missing_tool'
    "
    [[ "$output" == *"install"* ]]
}

# check_dependencies
@test "check_dependencies verifies jq" {
    if ! command -v jq &>/dev/null; then
        skip "jq not installed"
    fi
    # Should not fail if jq is present
    run bash -c "source '$LIB_DIR/errors.sh'; source '$LIB_DIR/log.sh'; source '$LIB_DIR/constants.sh'; export LOG_FILE='$LOG_FILE'; source '$LIB_DIR/core.sh'; check_dependencies"
    [ "$status" -eq 0 ]
}

# substitute_prompt_vars
@test "substitute_prompt_vars replaces \$BARF_ISSUE_ID" {
    echo 'Issue: $BARF_ISSUE_ID' > "$TEST_TMPDIR/prompt.md"
    BARF_ISSUE_ID="001"
    result=$(substitute_prompt_vars "$TEST_TMPDIR/prompt.md")
    [ "$result" = "Issue: 001" ]
}

@test "substitute_prompt_vars replaces \${BARF_ISSUE_ID}" {
    echo 'Issue: ${BARF_ISSUE_ID}' > "$TEST_TMPDIR/prompt.md"
    BARF_ISSUE_ID="002"
    result=$(substitute_prompt_vars "$TEST_TMPDIR/prompt.md")
    [ "$result" = "Issue: 002" ]
}

@test "substitute_prompt_vars replaces \$BARF_MODE" {
    echo 'Mode: $BARF_MODE' > "$TEST_TMPDIR/prompt.md"
    BARF_MODE="build"
    result=$(substitute_prompt_vars "$TEST_TMPDIR/prompt.md")
    [ "$result" = "Mode: build" ]
}

@test "substitute_prompt_vars replaces \$BARF_ITERATION" {
    echo 'Iteration: $BARF_ITERATION' > "$TEST_TMPDIR/prompt.md"
    BARF_ITERATION="5"
    result=$(substitute_prompt_vars "$TEST_TMPDIR/prompt.md")
    [ "$result" = "Iteration: 5" ]
}

@test "substitute_prompt_vars handles multiple variables" {
    cat > "$TEST_TMPDIR/prompt.md" <<'EOF'
Issue $BARF_ISSUE_ID in $BARF_MODE mode (iteration $BARF_ITERATION)
EOF
    BARF_ISSUE_ID="003"
    BARF_MODE="plan"
    BARF_ITERATION="2"
    result=$(substitute_prompt_vars "$TEST_TMPDIR/prompt.md")
    [ "$result" = "Issue 003 in plan mode (iteration 2)" ]
}

@test "substitute_prompt_vars handles empty variables" {
    echo 'Issue: $BARF_ISSUE_ID' > "$TEST_TMPDIR/prompt.md"
    unset BARF_ISSUE_ID
    result=$(substitute_prompt_vars "$TEST_TMPDIR/prompt.md")
    [ "$result" = "Issue: " ]
}

@test "substitute_prompt_vars replaces \$ISSUES_DIR" {
    echo 'Issues: $ISSUES_DIR' > "$TEST_TMPDIR/prompt.md"
    ISSUES_DIR="my-issues"
    result=$(substitute_prompt_vars "$TEST_TMPDIR/prompt.md")
    [ "$result" = "Issues: my-issues" ]
}

@test "substitute_prompt_vars replaces \$PLAN_DIR" {
    echo 'Plans: $PLAN_DIR' > "$TEST_TMPDIR/prompt.md"
    PLAN_DIR="my-plans"
    result=$(substitute_prompt_vars "$TEST_TMPDIR/prompt.md")
    [ "$result" = "Plans: my-plans" ]
}

@test "substitute_prompt_vars uses defaults for ISSUES_DIR and PLAN_DIR" {
    cat > "$TEST_TMPDIR/prompt.md" <<'EOF'
Issues in $ISSUES_DIR, plans in $PLAN_DIR
EOF
    unset ISSUES_DIR PLAN_DIR
    result=$(substitute_prompt_vars "$TEST_TMPDIR/prompt.md")
    [ "$result" = "Issues in issues, plans in plans" ]
}

# validate_issue_id
@test "validate_issue_id accepts valid ID '001'" {
    run validate_issue_id "001"
    [ "$status" -eq 0 ]
}

@test "validate_issue_id accepts valid ID '001-1'" {
    run validate_issue_id "001-1"
    [ "$status" -eq 0 ]
}

@test "validate_issue_id accepts valid ID '123-45'" {
    run validate_issue_id "123-45"
    [ "$status" -eq 0 ]
}

@test "validate_issue_id accepts alphanumeric ID 'PH1-S2-CRUD'" {
    run validate_issue_id "PH1-S2-CRUD"
    [ "$status" -eq 0 ]
}

@test "validate_issue_id rejects empty ID" {
    run validate_issue_id ""
    [ "$status" -ne 0 ]
}

@test "validate_issue_id rejects ID with spaces" {
    run validate_issue_id "001 bad"
    [ "$status" -ne 0 ]
}

@test "validate_issue_id rejects ID with special chars" {
    run validate_issue_id "001;rm -rf"
    [ "$status" -ne 0 ]
}

@test "validate_issue_id rejects path traversal" {
    run validate_issue_id "../etc/passwd"
    [ "$status" -ne 0 ]
}

# get_issue_path
@test "get_issue_path returns correct path" {
    export ISSUES_DIR="$TEST_TMPDIR/issues"
    result=$(get_issue_path "001")
    [ "$result" = "$TEST_TMPDIR/issues/001.md" ]
}

@test "get_issue_path handles sub-issue ID" {
    export ISSUES_DIR="$TEST_TMPDIR/issues"
    result=$(get_issue_path "001-2")
    [ "$result" = "$TEST_TMPDIR/issues/001-2.md" ]
}

@test "get_issue_path returns .working path when base file missing" {
    export ISSUES_DIR="$TEST_TMPDIR/issues"
    mkdir -p "$TEST_TMPDIR/issues"
    touch "$TEST_TMPDIR/issues/001.md.working"

    result=$(get_issue_path "001")
    [ "$result" = "$TEST_TMPDIR/issues/001.md.working" ]
}

@test "get_issue_path returns base path when unlocked" {
    export ISSUES_DIR="$TEST_TMPDIR/issues"
    mkdir -p "$TEST_TMPDIR/issues"
    touch "$TEST_TMPDIR/issues/001.md"

    result=$(get_issue_path "001")
    [ "$result" = "$TEST_TMPDIR/issues/001.md" ]
}

@test "get_issue_path prefers base path over .working when both exist" {
    export ISSUES_DIR="$TEST_TMPDIR/issues"
    mkdir -p "$TEST_TMPDIR/issues"
    touch "$TEST_TMPDIR/issues/001.md"
    touch "$TEST_TMPDIR/issues/001.md.working"

    result=$(get_issue_path "001")
    [ "$result" = "$TEST_TMPDIR/issues/001.md" ]
}

@test "get_issue_path returns base path when neither file exists" {
    export ISSUES_DIR="$TEST_TMPDIR/issues"
    mkdir -p "$TEST_TMPDIR/issues"

    result=$(get_issue_path "001")
    [ "$result" = "$TEST_TMPDIR/issues/001.md" ]
}
