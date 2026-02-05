#!/usr/bin/env bats
# Unit tests for lib/issue.sh

load '../helpers/test_helper'

setup() {
    setup_test_env
    load_lib "errors"
    load_lib "log"
    load_lib "core"
    load_lib "config"
    load_lib "issue"
}

teardown() {
    cleanup_test_env
}

# Helper to create test issue
create_test_issue() {
    local id="$1"
    local state="${2:-NEW}"
    local content="${3:-Test issue content}"

    cat > "$ISSUES_DIR/${id}.md" <<EOF
---
id=$id
title=Test Issue $id
state=$state
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---

# Test Issue $id

$content
EOF
}

# ==================== Frontmatter Parsing ====================

@test "issue_parse_frontmatter extracts id" {
    create_test_issue "001"
    issue_parse_frontmatter "$ISSUES_DIR/001.md"
    [ "$ISSUE_ID" = "001" ]
}

@test "issue_parse_frontmatter extracts title" {
    create_test_issue "001"
    issue_parse_frontmatter "$ISSUES_DIR/001.md"
    [ "$ISSUE_TITLE" = "Test Issue 001" ]
}

@test "issue_parse_frontmatter extracts state" {
    create_test_issue "001" "IN_PROGRESS"
    issue_parse_frontmatter "$ISSUES_DIR/001.md"
    [ "$ISSUE_STATE" = "IN_PROGRESS" ]
}

@test "issue_parse_frontmatter extracts children" {
    cat > "$ISSUES_DIR/001.md" <<EOF
---
id=001
title=Parent Issue
state=SPLIT
children=001-1,001-2
---
# Parent
EOF
    issue_parse_frontmatter "$ISSUES_DIR/001.md"
    [ "$ISSUE_CHILDREN" = "001-1,001-2" ]
}

@test "issue_parse_frontmatter handles empty values" {
    create_test_issue "001"
    issue_parse_frontmatter "$ISSUES_DIR/001.md"
    [ "$ISSUE_PARENT" = "" ]
}

@test "issue_parse_frontmatter preserves content after frontmatter" {
    create_test_issue "001" "NEW" "Custom content here"
    local content
    content=$(issue_get_content "$ISSUES_DIR/001.md")
    [[ "$content" == *"Custom content here"* ]]
}

# ==================== Issue Getters ====================

@test "issue_get_state returns current state" {
    create_test_issue "001" "PLANNED"
    local state
    state=$(issue_get_state "001")
    [ "$state" = "PLANNED" ]
}

@test "issue_get_split_count returns split count" {
    cat > "$ISSUES_DIR/002.md" <<EOF
---
id=002
title=Split Issue
state=SPLIT
split_count=2
---
# Split
EOF
    local count
    count=$(issue_get_split_count "002")
    [ "$count" -eq 2 ]
}

@test "issue_get_split_count works with locked file" {
    cat > "$ISSUES_DIR/003.md.working" <<EOF
---
id=003
title=Locked Issue
state=IN_PROGRESS
split_count=3
---
# Locked
EOF
    local count
    count=$(issue_get_split_count "003")
    [ "$count" -eq 3 ]
}

@test "issue_exists returns 0 for existing issue" {
    create_test_issue "001"
    issue_exists "001"
}

@test "issue_exists returns 1 for missing issue" {
    ! issue_exists "999"
}

# ==================== Issue Setters ====================

@test "issue_set_state updates state in file" {
    create_test_issue "001" "NEW"
    issue_set_state "001" "PLANNED"
    local state
    state=$(issue_get_state "001")
    [ "$state" = "PLANNED" ]
}

@test "issue_set_state preserves other metadata" {
    create_test_issue "001" "NEW"
    issue_set_state "001" "PLANNED"
    issue_parse_frontmatter "$ISSUES_DIR/001.md"
    [ "$ISSUE_TITLE" = "Test Issue 001" ]
}

@test "issue_set_state preserves content" {
    create_test_issue "001" "NEW" "Important content"
    issue_set_state "001" "PLANNED"
    local content
    content=$(issue_get_content "$ISSUES_DIR/001.md")
    [[ "$content" == *"Important content"* ]]
}

@test "issue_update_metadata updates specific field" {
    create_test_issue "001"
    issue_update_metadata "001" "split_count" "3"
    local count
    count=$(issue_get_split_count "001")
    [ "$count" -eq 3 ]
}

@test "issue_update_metadata works with locked file" {
    cat > "$ISSUES_DIR/004.md.working" <<EOF
---
id=004
title=Locked for Update
state=IN_PROGRESS
split_count=0
---
# Content
EOF
    issue_update_metadata "004" "split_count" "1"
    local count
    count=$(issue_get_split_count "004")
    [ "$count" -eq 1 ]
}

@test "issue_increment_split_count works with locked file" {
    cat > "$ISSUES_DIR/005.md.working" <<EOF
---
id=005
title=Locked for Increment
state=IN_PROGRESS
split_count=2
---
# Content
EOF
    issue_increment_split_count "005"
    local count
    count=$(issue_get_split_count "005")
    [ "$count" -eq 3 ]
}

@test "issue_update_metadata updates timestamp" {
    create_test_issue "001"
    issue_update_metadata "001" "state" "PLANNED"
    issue_parse_frontmatter "$ISSUES_DIR/001.md"
    # Updated should be today's date
    [[ "$ISSUE_UPDATED" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]]
}

# ==================== State Machine ====================

@test "state_can_transition allows NEW to PLANNED" {
    state_can_transition "NEW" "PLANNED"
}

@test "state_can_transition allows NEW to INTERVIEWED" {
    state_can_transition "NEW" "INTERVIEWED"
}

@test "state_can_transition allows PLANNED to IN_PROGRESS" {
    state_can_transition "PLANNED" "IN_PROGRESS"
}

@test "state_can_transition allows IN_PROGRESS to COMPLETED" {
    state_can_transition "IN_PROGRESS" "COMPLETED"
}

@test "state_can_transition allows IN_PROGRESS to STUCK" {
    state_can_transition "IN_PROGRESS" "STUCK"
}

@test "state_can_transition allows IN_PROGRESS to SPLIT" {
    state_can_transition "IN_PROGRESS" "SPLIT"
}

@test "state_can_transition rejects NEW to COMPLETED" {
    ! state_can_transition "NEW" "COMPLETED"
}

@test "state_can_transition rejects COMPLETED to anything" {
    ! state_can_transition "COMPLETED" "IN_PROGRESS"
}

@test "state_transition updates state when valid" {
    create_test_issue "001" "NEW"
    state_transition "001" "PLANNED"
    local state
    state=$(issue_get_state "001")
    [ "$state" = "PLANNED" ]
}

@test "state_transition fails on invalid transition" {
    create_test_issue "001" "NEW"
    run state_transition "001" "COMPLETED"
    [ "$status" -ne 0 ]
}

# ==================== Auto-Selection ====================

@test "auto_select_issue selects IN_PROGRESS first" {
    create_test_issue "001" "NEW"
    create_test_issue "002" "IN_PROGRESS"
    create_test_issue "003" "PLANNED"
    local selected
    selected=$(auto_select_issue "build")
    [ "$selected" = "002" ]
}

@test "auto_select_issue selects PLANNED when no IN_PROGRESS" {
    create_test_issue "001" "NEW"
    create_test_issue "002" "PLANNED"
    local selected
    selected=$(auto_select_issue "build")
    [ "$selected" = "002" ]
}

@test "auto_select_issue selects NEW when no PLANNED" {
    create_test_issue "001" "NEW"
    create_test_issue "002" "COMPLETED"
    local selected
    selected=$(auto_select_issue "build")
    [ "$selected" = "001" ]
}

@test "auto_select_issue fails when no issues available" {
    create_test_issue "001" "COMPLETED"
    run auto_select_issue "build"
    [ "$status" -ne 0 ]
}

@test "auto_select_issue prioritizes leaf issues over parents" {
    # Parent is IN_PROGRESS but has incomplete children
    cat > "$ISSUES_DIR/001.md" <<EOF
---
id=001
state=SPLIT
children=001-1,001-2
---
# Parent
EOF
    create_test_issue "001-1" "IN_PROGRESS"
    create_test_issue "001-2" "NEW"

    local selected
    selected=$(auto_select_issue "build")
    [ "$selected" = "001-1" ]
}

@test "auto_select_issue in plan mode selects only NEW issues" {
    create_test_issue "001" "PLANNED"
    create_test_issue "002" "NEW"
    create_test_issue "003" "IN_PROGRESS"
    local selected
    selected=$(auto_select_issue "plan")
    [ "$selected" = "002" ]
}

@test "auto_select_issue in plan mode skips PLANNED issues" {
    create_test_issue "001" "PLANNED"
    create_test_issue "002" "PLANNED"
    create_test_issue "003" "NEW"
    local selected
    selected=$(auto_select_issue "plan")
    [ "$selected" = "003" ]
}

@test "auto_select_issue in plan mode fails when no NEW issues" {
    create_test_issue "001" "PLANNED"
    create_test_issue "002" "IN_PROGRESS"
    create_test_issue "003" "COMPLETED"
    run auto_select_issue "plan"
    [ "$status" -ne 0 ]
    [[ "$output" == *"No NEW issues to plan"* ]]
}

# ==================== File Locking ====================

@test "issue_lock renames file to .working" {
    create_test_issue "001"
    issue_lock "001"
    [ -f "$ISSUES_DIR/001.md.working" ]
    [ ! -f "$ISSUES_DIR/001.md" ]
}

@test "issue_unlock restores original filename" {
    create_test_issue "001"
    issue_lock "001"
    issue_unlock "001"
    [ -f "$ISSUES_DIR/001.md" ]
    [ ! -f "$ISSUES_DIR/001.md.working" ]
}

@test "issue_lock fails if already locked" {
    create_test_issue "001"
    issue_lock "001"
    run issue_lock "001"
    [ "$status" -ne 0 ]
}

@test "issue_is_locked returns 0 when locked" {
    create_test_issue "001"
    issue_lock "001"
    issue_is_locked "001"
}

@test "issue_is_locked returns 1 when not locked" {
    create_test_issue "001"
    ! issue_is_locked "001"
}

# ==================== Completion Check ====================

@test "issue_is_complete returns 0 for COMPLETED" {
    create_test_issue "001" "COMPLETED"
    issue_is_complete "001"
}

@test "issue_is_complete returns 1 for IN_PROGRESS" {
    create_test_issue "001" "IN_PROGRESS"
    ! issue_is_complete "001"
}

@test "issue_is_complete checks children for SPLIT" {
    cat > "$ISSUES_DIR/001.md" <<EOF
---
id=001
state=SPLIT
children=001-1,001-2
---
# Parent
EOF
    create_test_issue "001-1" "COMPLETED"
    create_test_issue "001-2" "COMPLETED"
    issue_is_complete "001"
}

@test "issue_is_complete returns 1 when children incomplete" {
    cat > "$ISSUES_DIR/001.md" <<EOF
---
id=001
state=SPLIT
children=001-1,001-2
---
# Parent
EOF
    create_test_issue "001-1" "COMPLETED"
    create_test_issue "001-2" "IN_PROGRESS"
    ! issue_is_complete "001"
}

# ==================== Mark Stuck ====================

@test "issue_mark_stuck sets state to STUCK" {
    create_test_issue "001" "IN_PROGRESS"
    issue_mark_stuck "001" "Tests failed"
    local state
    state=$(issue_get_state "001")
    [ "$state" = "STUCK" ]
}

@test "issue_mark_stuck adds reason to progress notes" {
    create_test_issue "001" "IN_PROGRESS"
    issue_mark_stuck "001" "Context overflow"
    local content
    content=$(cat "$ISSUES_DIR/001.md")
    [[ "$content" == *"Context overflow"* ]]
}

# ==================== State Normalization ====================

@test "issue_load normalizes COMPLETE to COMPLETED" {
    # Create issue with COMPLETE (typo)
    cat > "$ISSUES_DIR/001.md" <<'EOF'
---
id=001
title=Test Issue
state=COMPLETE
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Test
EOF
    issue_load "001"
    [ "$ISSUE_STATE" = "COMPLETED" ]
}

@test "issue_get_state normalizes COMPLETE to COMPLETED" {
    cat > "$ISSUES_DIR/001.md" <<'EOF'
---
id=001
state=COMPLETE
---
# Test
EOF
    local state
    state=$(issue_get_state "001")
    [ "$state" = "COMPLETED" ]
}
