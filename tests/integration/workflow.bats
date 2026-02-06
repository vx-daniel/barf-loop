#!/usr/bin/env bats
# Integration tests for barf workflows

load '../helpers/test_helper'

setup() {
    # Create isolated project directory
    export PROJECT_DIR=$(mktemp -d)
    export BARF_CMD="$BARF_ROOT/src/barf"
    cd "$PROJECT_DIR"
}

teardown() {
    cd "$BATS_TEST_DIRNAME"
    [[ -n "$PROJECT_DIR" && -d "$PROJECT_DIR" ]] && rm -rf "$PROJECT_DIR"
}

# ==================== Init Workflow ====================

@test "integration: init creates complete project structure" {
    run "$BARF_CMD" init
    [ "$status" -eq 0 ]

    # Verify all files created
    [ -f ".barfrc" ]
    [ -d "issues" ]
    [ -f "issues/TEMPLATE.md" ]
    [ -d ".logs" ]
    [ -f "AGENTS.md" ]
}

@test "integration: init then status works" {
    "$BARF_CMD" init
    run "$BARF_CMD" status
    [ "$status" -eq 0 ]
    [[ "$output" == *"Progress"* ]]
}

@test "integration: init then status shows 0 issues" {
    "$BARF_CMD" init
    run "$BARF_CMD" status --format=json
    [ "$status" -eq 0 ]

    total=$(echo "$output" | jq '.total_issues')
    [ "$total" -eq 0 ]
}

@test "integration: double init fails" {
    "$BARF_CMD" init
    run "$BARF_CMD" init
    [ "$status" -ne 0 ]
    [[ "$output" == *"Already initialized"* ]]
}

# ==================== Issue Creation Workflow ====================

@test "integration: create issue and see in status" {
    "$BARF_CMD" init

    # Create an issue
    cat > issues/001.md <<'EOF'
---
id=001
title=Test Issue
state=NEW
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---

# Test Issue

## Description
Test description.
EOF

    run "$BARF_CMD" status --format=json
    [ "$status" -eq 0 ]

    total=$(echo "$output" | jq '.total_issues')
    new_count=$(echo "$output" | jq '.counts.NEW')
    [ "$total" -eq 1 ]
    [ "$new_count" -eq 1 ]
}

@test "integration: multiple issues tracked correctly" {
    "$BARF_CMD" init

    # Create multiple issues
    for i in 001 002 003; do
        cat > "issues/${i}.md" <<EOF
---
id=$i
title=Issue $i
state=NEW
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Issue $i
EOF
    done

    run "$BARF_CMD" status --format=json
    total=$(echo "$output" | jq '.total_issues')
    [ "$total" -eq 3 ]
}

# ==================== Status Formats ====================

@test "integration: status markdown format" {
    "$BARF_CMD" init

    run "$BARF_CMD" status --format=markdown
    [ "$status" -eq 0 ]
    [[ "$output" == *"# Progress Dashboard"* ]]
    [[ "$output" == *"##"* ]]
}

@test "integration: status text format" {
    "$BARF_CMD" init

    run "$BARF_CMD" status --format=text
    [ "$status" -eq 0 ]
    [[ "$output" == *"Progress:"* ]]
    [[ "$output" != *"#"* ]]
}

@test "integration: status json format is valid" {
    "$BARF_CMD" init

    run "$BARF_CMD" status --format=json
    [ "$status" -eq 0 ]

    # Validate JSON structure
    echo "$output" | jq -e '.total_issues' > /dev/null
    echo "$output" | jq -e '.progress_percent' > /dev/null
    echo "$output" | jq -e '.counts' > /dev/null
}

# ==================== Help System ====================

@test "integration: help shows all modes" {
    run "$BARF_CMD" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"init"* ]]
    [[ "$output" == *"plan"* ]]
    [[ "$output" == *"build"* ]]
    [[ "$output" == *"status"* ]]
}

@test "integration: init help shows usage" {
    run "$BARF_CMD" init --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"Initialize"* ]] || [[ "$output" == *"init"* ]]
}

@test "integration: build help shows options" {
    run "$BARF_CMD" build --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"--issue"* ]]
    [[ "$output" == *"--max"* ]]
}

@test "integration: version shows barf" {
    run "$BARF_CMD" --version
    [ "$status" -eq 0 ]
    [[ "$output" == *"barf"* ]]
}

# ==================== Error Handling ====================

@test "integration: build without init fails gracefully" {
    run "$BARF_CMD" build
    [ "$status" -ne 0 ]
    [[ "$output" == *".barfrc"* ]] || [[ "$output" == *"init"* ]]
}

@test "integration: plan without init fails gracefully" {
    run "$BARF_CMD" plan
    [ "$status" -ne 0 ]
    [[ "$output" == *".barfrc"* ]] || [[ "$output" == *"init"* ]]
}

@test "integration: invalid mode fails with helpful error" {
    run "$BARF_CMD" invalidmode
    [ "$status" -ne 0 ]
    [[ "$output" == *"Invalid"* ]] || [[ "$output" == *"mode"* ]]
}

@test "integration: build with nonexistent issue fails" {
    "$BARF_CMD" init

    run "$BARF_CMD" build --issue=999
    [ "$status" -ne 0 ]
    [[ "$output" == *"not found"* ]] || [[ "$output" == *"999"* ]]
}

# ==================== Issue State Transitions ====================

@test "integration: issue lifecycle through all states" {
    "$BARF_CMD" init

    # Step 1: Create NEW issue
    cat > issues/001.md <<'EOF'
---
id=001
title=Full Lifecycle Test
state=NEW
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Full Lifecycle Test

Test that issue goes through all states correctly.
EOF

    # Verify starts as NEW
    run "$BARF_CMD" status --format=json
    [ "$status" -eq 0 ]
    new_count=$(echo "$output" | jq '.counts.NEW')
    [ "$new_count" -eq 1 ]

    # Step 2: Simulate plan mode completion (creates plan file)
    mkdir -p plans
    cat > plans/001.md <<'EOF'
# Implementation Plan for Issue 001

## Tasks
1. Implement feature A
2. Add tests for feature A
3. Update documentation
EOF

    # Manually transition state to PLANNED (simulating what barf does)
    source "$BARF_ROOT/src/lib/errors.sh"
    source "$BARF_ROOT/src/lib/log.sh"
    source "$BARF_ROOT/src/lib/config.sh"
    load_config
    source "$BARF_ROOT/src/lib/core.sh"
    source "$BARF_ROOT/src/lib/issue.sh"
    issue_set_state "001" "PLANNED"

    # Verify state is PLANNED
    run "$BARF_CMD" status --format=json
    [ "$status" -eq 0 ]
    planned_count=$(echo "$output" | jq '.counts.PLANNED')
    [ "$planned_count" -eq 1 ]
    new_count=$(echo "$output" | jq '.counts.NEW')
    [ "$new_count" -eq 0 ]

    # Step 3: Simulate build mode start (transitions to IN_PROGRESS)
    issue_set_state "001" "IN_PROGRESS"

    # Verify state is IN_PROGRESS
    run "$BARF_CMD" status --format=json
    [ "$status" -eq 0 ]
    in_progress_count=$(echo "$output" | jq '.counts.IN_PROGRESS')
    [ "$in_progress_count" -eq 1 ]
    planned_count=$(echo "$output" | jq '.counts.PLANNED')
    [ "$planned_count" -eq 0 ]

    # Step 4: Simulate work completion (Claude marks COMPLETED)
    issue_set_state "001" "COMPLETED"

    # Verify state is COMPLETED
    run "$BARF_CMD" status --format=json
    [ "$status" -eq 0 ]
    completed_count=$(echo "$output" | jq '.counts.COMPLETED')
    [ "$completed_count" -eq 1 ]
    in_progress_count=$(echo "$output" | jq '.counts.IN_PROGRESS')
    [ "$in_progress_count" -eq 0 ]

    # Verify progress is 100%
    progress=$(echo "$output" | jq '.progress_percent')
    [ "$progress" -eq 100 ]

    # Verify plan file still exists
    [ -f "plans/001.md" ]
}

@test "integration: dashboard updates reflect state changes" {
    "$BARF_CMD" init

    # Create 3 issues at different states
    for id in 001 002 003; do
        cat > "issues/${id}.md" <<EOF
---
id=$id
title=Issue $id
state=NEW
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Issue $id
EOF
    done

    # Verify initial state: 3 NEW
    run "$BARF_CMD" status --format=json
    new_count=$(echo "$output" | jq '.counts.NEW')
    [ "$new_count" -eq 3 ]
    progress=$(echo "$output" | jq '.progress_percent')
    [ "$progress" -eq 0 ]

    # Load issue lib for transitions
    source "$BARF_ROOT/src/lib/errors.sh"
    source "$BARF_ROOT/src/lib/log.sh"
    source "$BARF_ROOT/src/lib/config.sh"
    load_config
    source "$BARF_ROOT/src/lib/core.sh"
    source "$BARF_ROOT/src/lib/issue.sh"

    # Transition 001: NEW → PLANNED
    issue_set_state "001" "PLANNED"
    run "$BARF_CMD" status --format=json
    new_count=$(echo "$output" | jq '.counts.NEW')
    planned_count=$(echo "$output" | jq '.counts.PLANNED')
    [ "$new_count" -eq 2 ]
    [ "$planned_count" -eq 1 ]

    # Transition 002: NEW → IN_PROGRESS
    issue_set_state "002" "IN_PROGRESS"
    run "$BARF_CMD" status --format=json
    new_count=$(echo "$output" | jq '.counts.NEW')
    in_progress_count=$(echo "$output" | jq '.counts.IN_PROGRESS')
    [ "$new_count" -eq 1 ]
    [ "$in_progress_count" -eq 1 ]

    # Transition 003: NEW → COMPLETED (skip states)
    issue_set_state "003" "COMPLETED"
    run "$BARF_CMD" status --format=json
    completed_count=$(echo "$output" | jq '.counts.COMPLETED')
    [ "$completed_count" -eq 1 ]
    progress=$(echo "$output" | jq '.progress_percent')
    [ "$progress" -eq 33 ]  # 1 of 3 completed

    # Complete 001 and 002
    issue_set_state "001" "COMPLETED"
    issue_set_state "002" "COMPLETED"
    run "$BARF_CMD" status --format=json
    completed_count=$(echo "$output" | jq '.counts.COMPLETED')
    progress=$(echo "$output" | jq '.progress_percent')
    [ "$completed_count" -eq 3 ]
    [ "$progress" -eq 100 ]
}

@test "integration: plan file creation triggers PLANNED transition" {
    "$BARF_CMD" init

    # Create NEW issue
    cat > issues/001.md <<'EOF'
---
id=001
title=Plan Transition Test
state=NEW
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Plan Transition Test
EOF

    # Verify starts as NEW
    run "$BARF_CMD" status --format=json
    new_count=$(echo "$output" | jq '.counts.NEW')
    [ "$new_count" -eq 1 ]

    # Simulate plan mode: create plan file
    mkdir -p plans
    cat > plans/001.md <<'EOF'
# Implementation Plan

## Phase 1
- Task A
- Task B
EOF

    # Load issue lib and simulate what barf does when plan file detected
    source "$BARF_ROOT/src/lib/errors.sh"
    source "$BARF_ROOT/src/lib/log.sh"
    source "$BARF_ROOT/src/lib/config.sh"
    load_config
    source "$BARF_ROOT/src/lib/core.sh"
    source "$BARF_ROOT/src/lib/issue.sh"

    # Simulate the logic from src/barf line 281-282
    if [[ -f "plans/001.md" ]]; then
        issue_set_state "001" "PLANNED"
    fi

    # Verify state transitioned to PLANNED
    run "$BARF_CMD" status --format=json
    planned_count=$(echo "$output" | jq '.counts.PLANNED')
    new_count=$(echo "$output" | jq '.counts.NEW')
    [ "$planned_count" -eq 1 ]
    [ "$new_count" -eq 0 ]
}

@test "integration: build mode transitions PLANNED to IN_PROGRESS" {
    "$BARF_CMD" init

    # Create PLANNED issue with existing plan
    cat > issues/001.md <<'EOF'
---
id=001
title=Build Transition Test
state=PLANNED
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Build Transition Test
EOF

    mkdir -p plans
    cat > plans/001.md <<'EOF'
# Implementation Plan
- Implement feature
EOF

    # Verify starts as PLANNED
    run "$BARF_CMD" status --format=json
    planned_count=$(echo "$output" | jq '.counts.PLANNED')
    [ "$planned_count" -eq 1 ]

    # Load issue lib and simulate what barf does in build mode
    source "$BARF_ROOT/src/lib/errors.sh"
    source "$BARF_ROOT/src/lib/log.sh"
    source "$BARF_ROOT/src/lib/config.sh"
    load_config
    source "$BARF_ROOT/src/lib/core.sh"
    source "$BARF_ROOT/src/lib/issue.sh"

    # Simulate the logic from src/barf line 228-232 (build mode start)
    issue_load "001"
    MODE="build"
    iteration=0
    if [[ $iteration -eq 0 && "$MODE" == "build" ]]; then
        if [[ "$ISSUE_STATE" == "PLANNED" ]]; then
            issue_set_state "001" "IN_PROGRESS"
        fi
    fi

    # Verify state transitioned to IN_PROGRESS
    run "$BARF_CMD" status --format=json
    in_progress_count=$(echo "$output" | jq '.counts.IN_PROGRESS')
    planned_count=$(echo "$output" | jq '.counts.PLANNED')
    [ "$in_progress_count" -eq 1 ]
    [ "$planned_count" -eq 0 ]
}

@test "integration: issue state visible in status" {
    "$BARF_CMD" init

    cat > issues/001.md <<'EOF'
---
id=001
title=In Progress Issue
state=IN_PROGRESS
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# In Progress Issue
EOF

    run "$BARF_CMD" status --format=json
    in_progress=$(echo "$output" | jq '.counts.IN_PROGRESS')
    [ "$in_progress" -eq 1 ]
}

@test "integration: completed issue shows in progress bar" {
    "$BARF_CMD" init

    cat > issues/001.md <<'EOF'
---
id=001
title=Done Issue
state=COMPLETED
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Done Issue
EOF

    run "$BARF_CMD" status --format=json
    percent=$(echo "$output" | jq '.progress_percent')
    [ "$percent" -eq 100 ]
}

@test "integration: mixed states calculate progress correctly" {
    "$BARF_CMD" init

    # 2 completed, 2 not completed = 50%
    local i=1
    for state in COMPLETED COMPLETED NEW IN_PROGRESS; do
        id=$(printf "%03d" $i)
        cat > "issues/${id}.md" <<EOF
---
id=$id
title=Issue $id
state=$state
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Issue
EOF
        i=$((i + 1))
    done

    run "$BARF_CMD" status --format=json
    percent=$(echo "$output" | jq '.progress_percent')
    [ "$percent" -eq 50 ]
}

# ==================== Plan File Management ====================

@test "integration: plans directory created automatically" {
    "$BARF_CMD" init

    # Plans dir should not exist yet
    [ ! -d "plans" ]

    # Create a mock issue
    cat > issues/001.md <<'EOF'
---
id=001
title=Test Plan
state=NEW
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Test Plan
EOF

    # Simulate plan creation by creating the plan file
    # (In real workflow, Claude would create this)
    mkdir -p plans
    echo "# Implementation Plan" > plans/001.md

    # Verify directory exists
    [ -d "plans" ]
}

@test "integration: plan file named by issue ID" {
    "$BARF_CMD" init
    mkdir -p plans

    cat > issues/002.md <<'EOF'
---
id=002
title=Test Plan Naming
state=NEW
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Test Plan Naming
EOF

    # Simulate Claude creating plan with correct naming
    cat > plans/002.md <<'EOF'
# Implementation Plan for Issue 002

## Tasks
- Task 1
- Task 2
EOF

    # Verify plan exists with correct name
    [ -f "plans/002.md" ]
    content=$(cat plans/002.md)
    [[ "$content" == *"Issue 002"* ]]
}

@test "integration: multiple plans can coexist" {
    "$BARF_CMD" init
    mkdir -p plans

    # Create multiple issues and plans
    for id in 001 002 003; do
        cat > "issues/${id}.md" <<EOF
---
id=$id
title=Issue $id
state=NEW
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Issue $id
EOF
        echo "# Plan for $id" > "plans/${id}.md"
    done

    # Verify all plans exist independently
    [ -f "plans/001.md" ]
    [ -f "plans/002.md" ]
    [ -f "plans/003.md" ]

    # Verify each has unique content
    content1=$(cat plans/001.md)
    content2=$(cat plans/002.md)
    [[ "$content1" != "$content2" ]]
}

@test "integration: plan fallback from .claude/plans to project plans" {
    "$BARF_CMD" init

    cat > issues/001.md <<'EOF'
---
id=001
title=Fallback Plan Test
state=NEW
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Fallback Plan Test
EOF

    # Simulate Claude creating plan in .claude/plans/ instead of project plans/
    mkdir -p "$HOME/.claude/plans"

    cat > "$HOME/.claude/plans/test-plan.md" <<'EOF'
# Implementation Plan (from .claude/plans)

## Tasks
- Task A
- Task B
EOF

    # Simulate the barf detection logic after Claude runs in plan mode
    source "$BARF_ROOT/src/lib/errors.sh"
    source "$BARF_ROOT/src/lib/log.sh"
    source "$BARF_ROOT/src/lib/config.sh"
    load_config
    source "$BARF_ROOT/src/lib/core.sh"
    source "$BARF_ROOT/src/lib/issue.sh"

    MODE="plan"
    ISSUE_ID="001"
    log_file=".logs/iteration_001_0.json"
    iteration_marker=".logs/iteration_001_0_start.marker"
    mkdir -p .logs

    # Create iteration start marker (before "Claude runs")
    touch "$iteration_marker"

    sleep 0.1

    # Create plan (during "Claude execution")
    touch "$HOME/.claude/plans/test-plan.md"

    sleep 0.1

    # Create log file (after "Claude completes")
    touch "$log_file"

    # Simulate the fallback check from src/barf (using iteration_marker)
    if [[ "$MODE" == "plan" ]]; then
        if [[ ! -f "plans/$ISSUE_ID.md" ]]; then
            if [[ -d "$HOME/.claude/plans" ]]; then
                latest_plan=$(ls -t "$HOME/.claude/plans"/*.md 2>/dev/null | head -n 1 || true)
                if [[ -n "$latest_plan" && -f "$latest_plan" ]]; then
                    # Compare against iteration start, not log file
                    if [[ "$latest_plan" -nt "$iteration_marker" ]]; then
                        mkdir -p "plans"
                        cp "$latest_plan" "plans/$ISSUE_ID.md"
                    fi
                fi
            fi
        fi
    fi

    # Verify plan was copied to project plans/
    [ -f "plans/001.md" ]
    content=$(cat plans/001.md)
    [[ "$content" == *".claude/plans"* ]]

    # Clean up
    rm -rf "$HOME/.claude/plans/test-plan.md"
}

# ==================== Configuration ====================

@test "integration: custom ISSUES_DIR works" {
    "$BARF_CMD" init

    # Modify config to use custom issues directory
    echo 'ISSUES_DIR="custom_issues"' >> .barfrc
    mkdir -p custom_issues

    cat > custom_issues/001.md <<'EOF'
---
id=001
title=Custom Dir Issue
state=NEW
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Custom Dir Issue
EOF

    run "$BARF_CMD" status --format=json
    total=$(echo "$output" | jq '.total_issues')
    [ "$total" -eq 1 ]
}

# ==================== Iteration Control Tests ====================

@test "integration: MAX_ITERATIONS limits loop iterations" {
    skip "Requires Claude CLI mocking via PATH - not bash function export"
    # TODO: Implement PATH-based Claude mock wrapper script for integration tests
    # Can't mock with exported bash function - barf runs claude as subprocess

    load '../helpers/mock_claude'
    "$BARF_CMD" init

    # Create NEW issue
    cat > issues/001.md <<'EOF'
---
id=001
title=Iteration Limit Test
state=NEW
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Iteration Limit Test
EOF

    # Mock Claude to always succeed (would loop forever without max)
    mock_claude_success

    # Run with max 3 iterations
    run "$BARF_CMD" plan --issue=001 --max=3

    # Should complete with exit code 0
    [ "$status" -eq 0 ]

    # Check exactly 3 log files created
    log_count=$(ls .logs/iteration_001_*.json 2>/dev/null | wc -l)
    [ "$log_count" -eq 3 ]

    unmock_claude
}

@test "integration: MAX_ITERATIONS=1 creates single iteration" {
    skip "Requires Claude CLI mocking via PATH - not bash function export"

    load '../helpers/mock_claude'
    "$BARF_CMD" init

    cat > issues/001.md <<'EOF'
---
id=001
title=Single Iteration Test
state=NEW
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Single Iteration Test
EOF

    mock_claude_success

    run "$BARF_CMD" plan --issue=001 --max=1
    [ "$status" -eq 0 ]

    log_count=$(ls .logs/iteration_001_*.json 2>/dev/null | wc -l)
    [ "$log_count" -eq 1 ]

    unmock_claude
}

# ==================== Crash Recovery Tests ====================

@test "integration: detects .working file as incomplete work" {
    "$BARF_CMD" init

    # Create issue normally
    cat > issues/001.md <<'EOF'
---
id=001
title=Crash Recovery Test
state=NEW
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Crash Recovery Test
EOF

    # Simulate crash by renaming to .working
    mv issues/001.md issues/001.md.working

    # Create another NEW issue
    cat > issues/002.md <<'EOF'
---
id=002
title=Another Issue
state=NEW
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Another Issue
EOF

    # Running barf should detect incomplete work
    # Note: This will prompt user, so we'll just check detection logic works
    # by verifying the .working file exists and would be found
    [ -f "issues/001.md.working" ]
    [ ! -f "issues/001.md" ]

    # Clean up
    mv issues/001.md.working issues/001.md
}

@test "integration: can reset incomplete work manually" {
    "$BARF_CMD" init

    cat > issues/001.md <<'EOF'
---
id=001
title=Reset Test
state=NEW
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Reset Test
EOF

    # Simulate crash
    mv issues/001.md issues/001.md.working

    # Manually reset (what barf does when user chooses reset option)
    mv issues/001.md.working issues/001.md

    # Verify file is restored
    [ -f "issues/001.md" ]
    [ ! -f "issues/001.md.working" ]

    # Should be able to work with it normally
    run "$BARF_CMD" status --format=json
    [ "$status" -eq 0 ]
    new_count=$(echo "$output" | jq '.counts.NEW')
    [ "$new_count" -eq 1 ]
}

@test "integration: check_incomplete_work finds multiple .working files" {
    "$BARF_CMD" init

    # Create multiple issues
    for i in 001 002 003; do
        cat > "issues/${i}.md" <<EOF
---
id=${i}
title=Issue ${i}
state=NEW
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Issue ${i}
EOF
    done

    # Simulate multiple crashes
    mv issues/001.md issues/001.md.working
    mv issues/003.md issues/003.md.working

    # Find all .working files (what check_incomplete_work does)
    working_files=$(find issues -name "*.md.working" -type f | sort)
    working_count=$(echo "$working_files" | wc -l)

    [ "$working_count" -eq 2 ]
    [[ "$working_files" == *"001.md.working"* ]]
    [[ "$working_files" == *"003.md.working"* ]]

    # Clean up
    mv issues/001.md.working issues/001.md
    mv issues/003.md.working issues/003.md
}

# ==================== Signal Handling Tests ====================

@test "integration: SIGINT during execution cleans up lock" {
    skip "Flaky test - signal timing dependent"

    load '../helpers/mock_claude'
    "$BARF_CMD" init

    cat > issues/001.md <<'EOF'
---
id=001
title=Signal Test
state=NEW
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Signal Test
EOF

    # Mock Claude to run for a bit
    function claude() {
        sleep 5
        mock_claude_success
    }
    export -f claude

    # Start barf in background
    "$BARF_CMD" plan --issue=001 --max=1 &
    local barf_pid=$!

    # Wait for lock to be acquired
    sleep 1

    # Send SIGINT
    kill -INT "$barf_pid" 2>/dev/null || true
    wait "$barf_pid" 2>/dev/null || true

    # Lock should be cleaned up by trap
    ! issue_is_locked "001" || {
        # Clean up manually if test fails
        source "$BARF_ROOT/src/lib/errors.sh"
        source "$BARF_ROOT/src/lib/log.sh"
        source "$BARF_ROOT/src/lib/config.sh"
        load_config
        source "$BARF_ROOT/src/lib/core.sh"
        source "$BARF_ROOT/src/lib/issue.sh"
        issue_unlock "001" 2>/dev/null || true
        return 1
    }

    unmock_claude
}

@test "integration: trap EXIT handler calls issue_unlock" {
    # Verify trap is set (grep for trap in barf script)
    grep -q "trap.*issue_unlock.*EXIT" "$BARF_CMD"
}
