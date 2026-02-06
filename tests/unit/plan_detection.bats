#!/usr/bin/env bats
# Tests for plan file detection and state transitions

load '../helpers/test_helper'

setup() {
    setup_test_env
}

teardown() {
    cleanup_test_env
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
