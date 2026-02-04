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
