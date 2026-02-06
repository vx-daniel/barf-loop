# Fix Plan File Detection Bug

## Problem

After running `barf plan`, the issue frontmatter `state` remains `NEW` instead of being updated to `PLANNED`, even though the plan file is successfully created.

### Root Cause

Lines 364-393 in `src/barf` check for plan files after iteration completes. The bug is in the timing check at line 384:

```bash
if [[ "$latest_plan" -nt "$log_file" ]]; then
```

This checks if the plan is **newer than** the log file. However:
1. Plan file is created during Claude execution (e.g., `18:29:02`)
2. Log file finishes writing AFTER Claude completes (e.g., `18:29:09`)
3. Plan is therefore OLDER than log file
4. Condition fails, plan not detected, state not updated

The check should verify if the plan was created during THIS iteration, not if it's newer than the final log.

## Solution - TDD Approach

### Phase 1: RED - Write Failing Test

Create test that reproduces the bug:

**File:** `tests/unit/plan_detection.bats` (new file)

```bash
#!/usr/bin/env bats
# Tests for plan file detection and state transitions

load '../helpers/test_helper'

setup() {
    setup_test_env
    export BARF_SCRIPT="$BARF_ROOT/src/barf"
}

teardown() {
    cleanup_test_env
}

@test "plan mode marks issue as PLANNED when plan file exists in plans/" {
    cd "$TEST_DIR"

    # Create issue with NEW state
    cat > issues/099.md <<'EOF'
---
id=099
title=Test Plan Detection
state=NEW
created=2026-02-05
updated=2026-02-05
---

# Test Issue
Test content.
EOF

    # Create plan file (simulating Claude creating it)
    mkdir -p plans
    echo "# Plan for 099" > plans/099.md

    # Mock Claude execution to skip actual API call
    export CLAUDE_CLI_MOCK=1

    # Run plan mode
    run timeout 10s "$BARF_SCRIPT" plan --issue=099

    # Verify state was updated to PLANNED
    run grep "^state=" issues/099.md
    echo "State line: $output"
    [[ "$output" == "state=PLANNED" ]]
}

@test "plan mode detects .claude/plans/ file created during iteration" {
    cd "$TEST_DIR"

    # Create issue
    cat > issues/098.md <<'EOF'
---
id=098
title=Test Claude Plans Detection
state=NEW
created=2026-02-05
updated=2026-02-05
---

# Test Issue
EOF

    # Simulate plan created in .claude/plans/ during iteration
    # (This simulates Claude Code creating plan in its default location)
    mkdir -p "$HOME/.claude/plans"

    # Create a plan that's timestamped during "iteration"
    # We'll create iteration log, then plan, then finish log
    # to simulate real timing

    mkdir -p .logs
    touch .logs/iteration_098_0.json  # Start iteration
    sleep 0.1

    # Plan created during iteration
    echo "# Plan for 098" > "$HOME/.claude/plans/test-plan-098.md"
    sleep 0.1

    # Log file finished (newer than plan)
    echo '{"usage":{"input_tokens":1000}}' > .logs/iteration_098_0.json

    # Now run the plan detection logic
    # (This would normally be in run_loop after iteration completes)

    ISSUE_ID=098
    MODE=plan
    PLAN_DIR=plans
    log_file=.logs/iteration_098_0.json

    source "$BARF_ROOT/src/lib/issue.sh"
    source "$BARF_ROOT/src/lib/config.sh"

    # Manually run the plan detection code from src/barf:364-393
    plan_dir="${PLAN_DIR:-plans}"
    plan_dir="${plan_dir%/}"
    plan_file="$plan_dir/$ISSUE_ID.md"

    detected=false

    # Check project plans directory
    if [[ -f "$plan_file" ]]; then
        detected=true
    fi

    # Fallback: Check .claude/plans/
    if [[ -d "$HOME/.claude/plans" ]]; then
        latest_plan=$(ls -t "$HOME/.claude/plans"/*.md 2>/dev/null | head -1)

        if [[ -n "$latest_plan" && -f "$latest_plan" ]]; then
            # BUG: This check fails because log is newer than plan
            if [[ "$latest_plan" -nt "$log_file" ]]; then
                detected=true
            fi
        fi
    fi

    # This will fail until bug is fixed
    [ "$detected" = "true" ]
}
```

### Phase 2: Verify RED - Run Failing Test

```bash
bats tests/unit/plan_detection.bats
```

Expected: Both tests should FAIL, demonstrating the bug.

### Phase 3: GREEN - Fix the Bug

**File:** `src/barf` (line 377-390)

Replace the timestamp comparison with a marker file approach:

```bash
# Before running Claude iteration (line ~276):
local iteration_marker=".logs/iteration_${ISSUE_ID}_${iteration}_start.marker"
touch "$iteration_marker"

# Then in plan detection (line ~383):
# Change from:
if [[ "$latest_plan" -nt "$log_file" ]]; then

# To:
if [[ "$latest_plan" -nt "$iteration_marker" ]]; then
```

This compares the plan against iteration START time, not iteration END time.

**Alternative simpler fix:** Remove the check entirely since we just ran plan mode:

```bash
# Line 383-390 - simplify to:
if [[ -n "$latest_plan" && -f "$latest_plan" ]]; then
    info "Found plan in .claude/plans/ - copying to $plan_file"
    mkdir -p "$plan_dir"
    cp "$latest_plan" "$plan_file"
    issue_set_state "$ISSUE_ID" "PLANNED"
    break
fi
```

### Phase 4: Verify GREEN - Run Passing Tests

```bash
bats tests/unit/plan_detection.bats
```

All tests should PASS.

### Phase 5: REFACTOR (if needed)

Clean up any redundant code, improve variable names, add comments.

## Critical Files

- `src/barf` (lines 244-405) - Main iteration loop and plan detection
- `src/lib/issue.sh` (lines 139-191) - State management
- `tests/unit/plan_detection.bats` (new) - Test file

## Verification

1. Run the new test - it should FAIL (RED)
2. Apply the fix
3. Run the test again - it should PASS (GREEN)
4. Run `barf plan --issue=009` manually
5. Verify `issues/009.md` frontmatter shows `state=PLANNED`
6. Verify `PROGRESS.md` shows issue 009 as PLANNED
7. Run all tests: `bats tests/`

## Implementation Notes

The simplest, most reliable fix is to create a marker file at iteration start and compare against that, rather than comparing against the final log file which is written after Claude completes.
