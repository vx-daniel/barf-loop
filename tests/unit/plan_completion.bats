#!/usr/bin/env bats
# Tests for plan completion detection (duplicate output prevention)

load '../helpers/test_helper'

setup() {
    setup_test_env
    load_lib "errors"
    load_lib "constants"
    load_lib "log"
    load_lib "output"
    load_lib "core"
    load_lib "config"
    load_lib "issue"
    set_defaults

    # Set up plan directory
    export PLAN_DIR="$TEST_TMPDIR/plans"
    mkdir -p "$PLAN_DIR"

    # Set MODE for loop_check_plan_completion
    export MODE="plan"
}

teardown() {
    cleanup_test_env
}

# Define loop_check_plan_completion (extracted from barf for unit testing)
loop_check_plan_completion() {
    local issue_id="$1"

    # Only applies to plan mode
    [[ "$MODE" != "plan" ]] && return 1

    local plan_dir="${PLAN_DIR:-plans}"
    plan_dir="${plan_dir%/}"
    local plan_file="$plan_dir/$issue_id.md"

    log_debug "Checking for plan file: $plan_file"

    if [[ -f "$plan_file" ]]; then
        # Read state directly from file (bypass cache to avoid mtime issues)
        local issue_path
        issue_path=$(get_issue_path "$issue_id")
        [[ -f "${issue_path}.working" ]] && issue_path="${issue_path}.working"

        local current_state
        current_state=$(grep -m1 '^state=' "$issue_path" 2>/dev/null | cut -d= -f2)

        if [[ "$current_state" == "PLANNED" ]]; then
            log_debug "Issue $issue_id already PLANNED (from file)"
            return 0
        fi

        info "Plan file created at $plan_file - marking issue as PLANNED"
        issue_set_state "$issue_id" "PLANNED"
        return 0
    fi

    log_debug "Plan file not found: $plan_file"
    return 1
}

# ==================== Duplicate Output Prevention ====================

@test "loop_check_plan_completion outputs message only once" {
    # Create test issue with NEW state
    create_test_issue "001" "NEW"

    # Create plan file
    echo "# Plan for 001" > "$PLAN_DIR/001.md"

    # First call should output message and set state
    run loop_check_plan_completion "001"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Plan file created"* ]]

    # Verify state was updated
    run grep "^state=" "$ISSUES_DIR/001.md"
    [[ "$output" == "state=PLANNED" ]]

    # Second call should NOT output message (already PLANNED)
    run loop_check_plan_completion "001"
    [ "$status" -eq 0 ]
    [[ "$output" != *"Plan file created"* ]]
}

@test "loop_check_plan_completion returns 0 when already PLANNED" {
    # Create test issue already in PLANNED state
    create_test_issue "002" "PLANNED"

    # Create plan file
    echo "# Plan for 002" > "$PLAN_DIR/002.md"

    # Call should return 0 without output
    run loop_check_plan_completion "002"
    [ "$status" -eq 0 ]
    [[ "$output" != *"Plan file created"* ]]
}

@test "loop_check_plan_completion returns 1 when no plan file" {
    # Create test issue
    create_test_issue "003" "NEW"

    # No plan file created

    run loop_check_plan_completion "003"
    [ "$status" -eq 1 ]
    [[ "$output" != *"Plan file created"* ]]
}

@test "loop_check_plan_completion returns 1 in non-plan mode" {
    # Create test issue
    create_test_issue "004" "NEW"

    # Create plan file
    echo "# Plan for 004" > "$PLAN_DIR/004.md"

    # Change mode to build
    MODE="build"

    run loop_check_plan_completion "004"
    [ "$status" -eq 1 ]
}

@test "loop_check_plan_completion handles locked .working files" {
    # Create locked test issue (simulates in-progress work)
    cat > "$ISSUES_DIR/005.md.working" <<'EOF'
---
id=005
title=Locked Issue
state=NEW
parent=
children=
split_count=0
---

# Locked Issue
EOF

    # Create plan file
    echo "# Plan for 005" > "$PLAN_DIR/005.md"

    # First call should output message
    run loop_check_plan_completion "005"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Plan file created"* ]]

    # Verify state was updated in .working file
    run grep "^state=" "$ISSUES_DIR/005.md.working"
    [[ "$output" == "state=PLANNED" ]]

    # Second call should NOT output message
    run loop_check_plan_completion "005"
    [ "$status" -eq 0 ]
    [[ "$output" != *"Plan file created"* ]]
}

@test "loop_check_plan_completion reads state directly from file (bypasses cache)" {
    # Create test issue
    create_test_issue "006" "NEW"

    # Create plan file
    echo "# Plan for 006" > "$PLAN_DIR/006.md"

    # Pre-load into cache with different state
    issue_load "006"

    # Manually update file state to PLANNED (simulating external change)
    sed -i 's/state=NEW/state=PLANNED/' "$ISSUES_DIR/006.md"

    # Even with stale cache, should detect PLANNED from file
    run loop_check_plan_completion "006"
    [ "$status" -eq 0 ]
    [[ "$output" != *"Plan file created"* ]]  # Should NOT output because file says PLANNED
}

# ==================== Edge Cases ====================

@test "loop_check_plan_completion handles trailing slash in PLAN_DIR" {
    export PLAN_DIR="$TEST_TMPDIR/plans/"

    create_test_issue "007" "NEW"
    echo "# Plan" > "$TEST_TMPDIR/plans/007.md"

    run loop_check_plan_completion "007"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Plan file created"* ]]
}

@test "loop_check_plan_completion with hyphenated issue ID" {
    # Create split issue
    cat > "$ISSUES_DIR/008-1.md" <<'EOF'
---
id=008-1
title=Split Issue
state=NEW
parent=008
children=
split_count=0
---

# Split Issue
EOF

    echo "# Plan for 008-1" > "$PLAN_DIR/008-1.md"

    run loop_check_plan_completion "008-1"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Plan file created"* ]]
}
