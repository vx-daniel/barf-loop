#!/usr/bin/env bats
# Unit tests for run_loop extracted functions

load '../helpers/test_helper'

setup() {
    setup_test_env
    setup_test_barfrc

    # Source all required libraries
    load_lib "errors"
    load_lib "log"
    load_lib "output"
    load_lib "config"
    load_lib "core"
    load_lib "issue"
    load_lib "context"
    load_lib "dashboard"

    # Set required globals for run_loop functions
    export PROMPTS_DIR="$BARF_ROOT/src/prompts"
    export MODE="plan"
    export ISSUE_ID="001"
    export MAX_ITERATIONS=0
    export PLAN_DIR="$TEST_TMPDIR/plans"

    # Create test directories
    mkdir -p "$PLAN_DIR"
    mkdir -p .logs

    # Extract and source only the extracted loop functions from barf
    # This avoids executing the main script logic
    _extract_loop_functions() {
        awk '/^loop_handle_overflow\(\)/,/^# Run the main loop/ {
            if (/^# Run the main loop/) exit;
            print
        }' "$BARF_ROOT/src/barf"
    }
    eval "$(_extract_loop_functions)"
}

teardown() {
    cleanup_test_env
}

# ==================== Test Infrastructure ====================

@test "run_loop test infrastructure works" {
    # Sanity check that test setup works
    [ -d "$TEST_TMPDIR" ]
    [ -d "$PLAN_DIR" ]
    [ -n "$PROMPTS_DIR" ]
}

# ==================== Overflow Handling ====================
# Tests for loop_handle_overflow() function

@test "loop_handle_overflow returns split when under max splits" {
    create_test_issue "001" "IN_PROGRESS"
    export MAX_AUTO_SPLITS=3

    # Create mock log file with high token usage
    cat > "$TEST_TMPDIR/output.json" <<'EOF'
{"type":"message_start","message":{"usage":{"cache_creation_input_tokens":160000}}}
EOF

    # Capture stdout only (echo outputs model decision)
    result=$(loop_handle_overflow "001" "$TEST_TMPDIR/output.json" "sonnet" "after" 2>&1 | grep "^split:\|^escalate:")

    [[ "$result" == "split:"* ]]
}

@test "loop_handle_overflow returns escalate at max splits" {
    create_test_issue_with_splits "001" "IN_PROGRESS" 3
    export MAX_AUTO_SPLITS=3

    cat > "$TEST_TMPDIR/output.json" <<'EOF'
{"type":"message_start","message":{"usage":{"cache_creation_input_tokens":160000}}}
EOF

    result=$(loop_handle_overflow "001" "$TEST_TMPDIR/output.json" "sonnet" "after" 2>&1 | grep "^split:\|^escalate:")
    [[ "$result" == "escalate:"* ]]
}

@test "loop_handle_overflow returns SPLIT_MODEL when splitting" {
    create_test_issue "001" "IN_PROGRESS"
    export MAX_AUTO_SPLITS=3
    export SPLIT_MODEL="haiku"

    cat > "$TEST_TMPDIR/output.json" <<'EOF'
{"type":"message_start","message":{"usage":{"cache_creation_input_tokens":160000}}}
EOF

    result=$(loop_handle_overflow "001" "$TEST_TMPDIR/output.json" "sonnet" "after" 2>&1 | grep "^split:\|^escalate:")
    [[ "$result" == "split:haiku" ]]
}

@test "loop_handle_overflow returns EXTENDED_CONTEXT_MODEL when escalating" {
    create_test_issue_with_splits "001" "IN_PROGRESS" 3
    export MAX_AUTO_SPLITS=3
    export EXTENDED_CONTEXT_MODEL="sonnet-1m"

    cat > "$TEST_TMPDIR/output.json" <<'EOF'
{"type":"message_start","message":{"usage":{"cache_creation_input_tokens":160000}}}
EOF

    result=$(loop_handle_overflow "001" "$TEST_TMPDIR/output.json" "sonnet" "after" 2>&1 | grep "^split:\|^escalate:")
    [[ "$result" == "escalate:sonnet-1m" ]]
}

# ==================== Plan Detection ====================
# Tests for loop_check_plan_completion() function

@test "loop_check_plan_completion returns 0 when plan exists" {
    create_test_issue "001" "NEW"
    export MODE="plan"
    export ISSUE_ID="001"

    mkdir -p "$PLAN_DIR"
    echo "# Plan" > "$PLAN_DIR/001.md"

    local marker="$TEST_TMPDIR/marker"
    touch "$marker"

    run loop_check_plan_completion "001" "$marker"
    [ "$status" -eq 0 ]
}

@test "loop_check_plan_completion returns 1 when no plan" {
    create_test_issue "001" "NEW"
    export MODE="plan"
    export ISSUE_ID="001"

    local marker="$TEST_TMPDIR/marker"
    touch "$marker"

    run loop_check_plan_completion "001" "$marker"
    [ "$status" -eq 1 ]
}

@test "loop_check_plan_completion returns 1 in build mode" {
    create_test_issue "001" "IN_PROGRESS"
    export MODE="build"
    export ISSUE_ID="001"

    mkdir -p "$PLAN_DIR"
    echo "# Plan" > "$PLAN_DIR/001.md"

    local marker="$TEST_TMPDIR/marker"
    touch "$marker"

    run loop_check_plan_completion "001" "$marker"
    [ "$status" -eq 1 ]
}

@test "loop_check_plan_completion sets state to PLANNED" {
    create_test_issue "001" "NEW"
    export MODE="plan"
    export ISSUE_ID="001"

    mkdir -p "$PLAN_DIR"
    echo "# Plan" > "$PLAN_DIR/001.md"

    local marker="$TEST_TMPDIR/marker"
    touch "$marker"

    loop_check_plan_completion "001" "$marker" 2>/dev/null

    local state
    state=$(issue_get_state "001")
    [ "$state" = "PLANNED" ]
}
