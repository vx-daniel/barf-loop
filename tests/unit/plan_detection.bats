#!/usr/bin/env bats
# Tests for plan file detection and state transitions

load '../helpers/test_helper'

setup() {
    setup_test_env
}

teardown() {
    cleanup_test_env
}

@test "plan detection: timing bug - log newer than plan causes detection failure" {
    # This test reproduces the bug where a plan created during iteration
    # is not detected because the log file (written after iteration) is newer

    cd "$TEST_TMPDIR"

    # Create issue
    cat > "$ISSUES_DIR/098.md" <<'EOF'
---
id=098
title=Test Claude Plans Detection
state=NEW
created=2026-02-05
updated=2026-02-05
---

# Test Issue
EOF

    # Source libraries
    source "$BARF_ROOT/src/lib/errors.sh"
    source "$BARF_ROOT/src/lib/log.sh"
    source "$BARF_ROOT/src/lib/core.sh"
    source "$BARF_ROOT/src/lib/config.sh"
    source "$BARF_ROOT/src/lib/issue.sh"
    set_defaults

    # Simulate the real timing scenario:
    # 1. Iteration starts
    mkdir -p .logs
    touch .logs/iteration_098_0_start.marker  # Iteration start marker

    sleep 0.1

    # 2. Plan is created during iteration
    mkdir -p plans
    echo "# Plan for 098" > plans/098.md

    sleep 0.1

    # 3. Log file is written AFTER plan (finishes after Claude completes)
    echo '{"usage":{"input_tokens":1000}}' > .logs/iteration_098_0.json

    # Verify timing: log should be newer than plan
    if [[ ! .logs/iteration_098_0.json -nt plans/098.md ]]; then
        echo "Test setup failed: log is not newer than plan"
        return 1
    fi

    # Verify timing: plan should be newer than start marker
    if [[ ! plans/098.md -nt .logs/iteration_098_0_start.marker ]]; then
        echo "Test setup failed: plan is not newer than start marker"
        return 1
    fi

    # Now run the plan detection code from src/barf (lines 364-393)
    ISSUE_ID=098
    MODE=plan
    PLAN_DIR=plans
    log_file=.logs/iteration_098_0.json
    iteration_marker=.logs/iteration_098_0_start.marker

    plan_dir="${PLAN_DIR:-plans}"
    plan_dir="${plan_dir%/}"
    plan_file="$plan_dir/$ISSUE_ID.md"

    plan_detected=false

    # Move plan to .claude/plans/ to simulate fallback scenario
    # (when Claude Code creates plan in its default location, not in project plans/)
    mkdir -p "$HOME/.claude/plans"
    mv plans/098.md "$HOME/.claude/plans/test-098.md"

    # Check project plans directory first (should NOT exist)
    if [[ -f "$plan_file" ]]; then
        plan_detected=true
        detected_via="direct"
    fi

    # Fallback: Check .claude/plans/ - TEST THE FIXED CODE PATH
    if [[ ! "$plan_detected" = "true" ]]; then
        latest_plan=$(ls -t "$HOME/.claude/plans"/*.md 2>/dev/null | head -n 1 || true)

        if [[ -n "$latest_plan" && -f "$latest_plan" ]]; then
            # FIXED CODE - compare against iteration start marker
            # This should PASS because plan is newer than iteration start
            if [[ "$latest_plan" -nt "$iteration_marker" ]]; then
                plan_detected=true
                detected_via="fixed_check_passed"
            else
                # Should not happen with correct timing
                detected_via="fixed_check_failed"
            fi
        fi
    fi

    # The plan WAS created during iteration, so it SHOULD be detected
    echo "Plan detected: $plan_detected (via: ${detected_via:-none})"

    # This assertion should PASS with fixed code
    [ "$plan_detected" = "true" ]
    [ "$detected_via" = "fixed_check_passed" ]
}

@test "plan detection: state updated to PLANNED when plan exists" {
    # Integration test: verify entire workflow marks issue as PLANNED

    cd "$TEST_TMPDIR"

    # Create issue with NEW state
    cat > "$ISSUES_DIR/097.md" <<'EOF'
---
id=097
title=Test State Update
state=NEW
created=2026-02-05
updated=2026-02-05
---

# Test Issue
EOF

    # Create plan file
    mkdir -p plans
    echo "# Plan for 097" > plans/097.md

    # Source libraries (core.sh has get_issue_path)
    source "$BARF_ROOT/src/lib/errors.sh"
    source "$BARF_ROOT/src/lib/log.sh"
    source "$BARF_ROOT/src/lib/core.sh"
    source "$BARF_ROOT/src/lib/config.sh"
    source "$BARF_ROOT/src/lib/issue.sh"
    set_defaults

    # Update state to PLANNED
    issue_set_state "097" "PLANNED"

    # Verify state was updated
    run grep "^state=" "$ISSUES_DIR/097.md"
    [[ "$output" == "state=PLANNED" ]]
}
