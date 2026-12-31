#!/usr/bin/env bats
# Unit tests for lib/issue.sh

load '../helpers/test_helper'

setup() {
    setup_test_env
    load_lib "output"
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

# ==================== Cache Tests ====================

@test "issue_parse_frontmatter caches results" {
    # Enable cache explicitly for this test
    ISSUE_CACHE_ENABLED=1

    create_test_issue "001"

    # First call - cache miss, should parse file
    issue_parse_frontmatter "$ISSUES_DIR/001.md"
    local first_id="$ISSUE_ID"
    local first_title="$ISSUE_TITLE"

    # Second call - should be cache hit
    issue_parse_frontmatter "$ISSUES_DIR/001.md"
    local second_id="$ISSUE_ID"
    local second_title="$ISSUE_TITLE"

    # Values should match
    [ "$first_id" = "$second_id" ]
    [ "$first_id" = "001" ]
    [ "$first_title" = "$second_title" ]
    [ "$first_title" = "Test Issue 001" ]
}

@test "cache invalidated after update" {
    ISSUE_CACHE_ENABLED=1

    create_test_issue "001" "NEW"

    # Load and cache
    issue_load "001"
    [ "$ISSUE_STATE" = "NEW" ]

    # Update (should invalidate cache)
    issue_set_state "001" "PLANNED"

    # Reload (should get fresh data from file, not stale cache)
    issue_load "001"
    [ "$ISSUE_STATE" = "PLANNED" ]
}

@test "cache respects mtime changes" {
    ISSUE_CACHE_ENABLED=1

    create_test_issue "001"

    # Load and cache
    issue_parse_frontmatter "$ISSUES_DIR/001.md"
    local cached_title="$ISSUE_TITLE"
    [ "$cached_title" = "Test Issue 001" ]

    # Sleep briefly to ensure mtime changes
    sleep 1

    # Modify file directly (simulate external edit)
    sed -i.bak 's/title=.*/title=Modified Title/' "$ISSUES_DIR/001.md"
    rm -f "$ISSUES_DIR/001.md.bak"

    # Reload (should detect mtime change and re-parse)
    issue_parse_frontmatter "$ISSUES_DIR/001.md"
    [ "$ISSUE_TITLE" = "Modified Title" ]
    [ "$ISSUE_TITLE" != "$cached_title" ]
}

@test "cache can be disabled" {
    ISSUE_CACHE_ENABLED=0

    create_test_issue "001"

    # Should still work without cache
    issue_parse_frontmatter "$ISSUES_DIR/001.md"
    [ "$ISSUE_ID" = "001" ]
    [ "$ISSUE_TITLE" = "Test Issue 001" ]

    # Verify cache remains empty
    # (We can't directly check ISSUE_CACHE size, but the test passes if no errors)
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
    # Cleanup
    issue_unlock "001"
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
    # Cleanup
    issue_unlock "001"
}

@test "issue_is_locked returns 0 when locked" {
    create_test_issue "001"
    issue_lock "001"
    issue_is_locked "001"
    # Cleanup
    issue_unlock "001"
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

# ==================== Atomic Locking Tests ====================

@test "issue_lock creates .locks directory with PID" {
    create_test_issue "001"

    issue_lock "001"

    # Check lock directory exists (in TEST_TMPDIR)
    [ -d "$TEST_TMPDIR/.locks/001" ]

    # Check PID file exists and contains current PID
    [ -f "$TEST_TMPDIR/.locks/001/pid" ]
    local stored_pid
    stored_pid=$(cat "$TEST_TMPDIR/.locks/001/pid")
    [ "$stored_pid" = "$$" ]

    # Check timestamp file exists
    [ -f "$TEST_TMPDIR/.locks/001/timestamp" ]

    # Cleanup
    issue_unlock "001"
}

@test "issue_lock moves file to .working" {
    create_test_issue "001"

    issue_lock "001"

    # Original file should not exist
    [ ! -f "$ISSUES_DIR/001.md" ]

    # .working file should exist
    [ -f "$ISSUES_DIR/001.md.working" ]

    # Cleanup
    issue_unlock "001"
}

@test "issue_lock fails on already-locked issue" {
    create_test_issue "001"

    # Lock in current process
    issue_lock "001"

    # Try to lock again (simulates another process)
    run bash -c "cd '$BARF_ROOT' && source src/lib/errors.sh && source src/lib/log.sh && source src/lib/config.sh && source src/lib/core.sh && source src/lib/issue.sh && export ISSUES_DIR='$ISSUES_DIR' && export LOG_FILE='$LOG_FILE' && issue_lock '001'"

    # Should fail
    [ "$status" -eq "$EXIT_LOCK_CONFLICT" ]
    [[ "$output" =~ "already locked" ]]

    # Cleanup
    issue_unlock "001"
}

@test "issue_lock error message includes PID and timestamp" {
    create_test_issue "001"

    # Lock with known PID
    issue_lock "001"

    # Try to lock again
    run bash -c "cd '$BARF_ROOT' && source src/lib/errors.sh && source src/lib/log.sh && source src/lib/config.sh && source src/lib/core.sh && source src/lib/issue.sh && export ISSUES_DIR='$ISSUES_DIR' && export LOG_FILE='$LOG_FILE' && issue_lock '001'"

    # Error message should include PID
    [[ "$output" =~ "PID:" ]]
    # Note: $$ in error message will be the PID of the current process, not the bash -c subprocess

    # Cleanup
    issue_unlock "001"
}

@test "issue_lock fails gracefully when issue not found" {
    # Try to lock non-existent issue
    run issue_lock "999"

    # Should fail with issue not found
    [ "$status" -eq "$EXIT_ISSUE_NOT_FOUND" ]
    [[ "$output" =~ "not found" ]]

    # Lock directory should not exist
    [ ! -d "$TEST_TMPDIR/.locks/999" ]
}

@test "issue_unlock removes .locks directory" {
    create_test_issue "001"

    issue_lock "001"
    [ -d "$TEST_TMPDIR/.locks/001" ]

    issue_unlock "001"

    # Lock directory should be removed
    [ ! -d "$TEST_TMPDIR/.locks/001" ]

    # File should be restored
    [ -f "$ISSUES_DIR/001.md" ]
    [ ! -f "$ISSUES_DIR/001.md.working" ]
}

@test "issue_is_locked detects .locks directory" {
    create_test_issue "001"

    # Not locked initially
    run issue_is_locked "001"
    [ "$status" -ne 0 ]

    # Lock it
    issue_lock "001"

    # Should be locked
    run issue_is_locked "001"
    [ "$status" -eq 0 ]

    # Unlock
    issue_unlock "001"

    # Should not be locked
    run issue_is_locked "001"
    [ "$status" -ne 0 ]
}

@test "issue_is_locked backwards compatible with .working file" {
    create_test_issue "001"

    # Manually create .working file without .locks directory
    mv "$ISSUES_DIR/001.md" "$ISSUES_DIR/001.md.working"

    # Should still detect as locked
    run issue_is_locked "001"
    [ "$status" -eq 0 ]

    # Cleanup
    mv "$ISSUES_DIR/001.md.working" "$ISSUES_DIR/001.md"
}

# ==================== Stale Lock Detection Tests ====================

@test "issue_lock_is_stale returns false for non-existent lock" {
    create_test_issue "001"

    run issue_lock_is_stale "001"
    [ "$status" -ne 0 ]  # Not stale (not locked)
}

@test "issue_lock_is_stale returns true for dead PID" {
    create_test_issue "001"

    # Create lock directory with fake PID
    mkdir -p "$TEST_TMPDIR/.locks/001"
    echo "999999" > "$TEST_TMPDIR/.locks/001/pid"  # PID that doesn't exist
    date -Iseconds > "$TEST_TMPDIR/.locks/001/timestamp" 2>/dev/null || date '+%Y-%m-%dT%H:%M:%S' > "$TEST_TMPDIR/.locks/001/timestamp"

    run issue_lock_is_stale "001"
    [ "$status" -eq 0 ]  # Stale

    # Cleanup
    rm -rf "$TEST_TMPDIR/.locks/001"
}

@test "issue_lock_is_stale returns false for current process" {
    create_test_issue "001"

    # Lock with current process
    issue_lock "001"

    # Should not be stale
    run issue_lock_is_stale "001"
    [ "$status" -ne 0 ]  # Not stale

    # Cleanup
    issue_unlock "001"
}

@test "issue_lock_clean removes stale lock" {
    create_test_issue "001"

    # Create stale lock
    mkdir -p "$TEST_TMPDIR/.locks/001"
    echo "999999" > "$TEST_TMPDIR/.locks/001/pid"
    date -Iseconds > "$TEST_TMPDIR/.locks/001/timestamp" 2>/dev/null || date '+%Y-%m-%dT%H:%M:%S' > "$TEST_TMPDIR/.locks/001/timestamp"
    mv "$ISSUES_DIR/001.md" "$ISSUES_DIR/001.md.working"

    # Clean stale lock
    run issue_lock_clean "001"
    [ "$status" -eq 0 ]  # Cleaned

    # Lock should be removed
    [ ! -d "$TEST_TMPDIR/.locks/001" ]

    # File should be restored
    [ -f "$ISSUES_DIR/001.md" ]
    [ ! -f "$ISSUES_DIR/001.md.working" ]
}

@test "issue_lock_clean does nothing for non-stale lock" {
    create_test_issue "001"

    # Lock with current process
    issue_lock "001"

    # Try to clean
    run issue_lock_clean "001"
    [ "$status" -ne 0 ]  # Not cleaned

    # Lock should still exist
    [ -d "$TEST_TMPDIR/.locks/001" ]
    [ -f "$ISSUES_DIR/001.md.working" ]

    # Cleanup
    issue_unlock "001"
}

# ==================== Concurrency Stress Tests ====================

@test "issue_lock prevents concurrent access (atomic test)" {
    create_test_issue "001"

    # Launch multiple lock attempts in parallel
    local success_count=0
    local failure_count=0

    for i in {1..5}; do
        (
            cd "$BARF_ROOT"
            # Source libs in a subshell - redirect stderr to avoid readonly variable warnings
            source src/lib/errors.sh 2>/dev/null || true
            source src/lib/log.sh 2>/dev/null || true
            source src/lib/config.sh 2>/dev/null || true
            source src/lib/core.sh 2>/dev/null || true
            source src/lib/issue.sh 2>/dev/null || true
            export ISSUES_DIR="$ISSUES_DIR"
            export LOG_FILE="$LOG_FILE"

            if issue_lock "001" 2>/dev/null; then
                sleep 0.1
                issue_unlock "001"
                exit 0
            else
                exit 1
            fi
        ) &
    done

    # Wait for all processes to complete and collect exit codes
    local exit_codes=()
    for job in $(jobs -p); do
        wait $job && exit_codes+=(0) || exit_codes+=($?)
    done

    # Count successes and failures
    for code in "${exit_codes[@]}"; do
        if [ "$code" -eq 0 ]; then
            success_count=$((success_count + 1))
        else
            failure_count=$((failure_count + 1))
        fi
    done

    # At least one should have succeeded
    [ "$success_count" -ge 1 ]

    # File should be in consistent state
    [ -f "$ISSUES_DIR/001.md" ] || [ -f "$ISSUES_DIR/001.md.working" ]
}

@test "issue_lock file integrity preserved under concurrent access" {
    create_test_issue "001" "NEW" "Original content line 1
Original content line 2
Original content line 3"

    # Store original content
    local original_content
    original_content=$(cat "$ISSUES_DIR/001.md")

    # Launch multiple lock/unlock cycles
    for i in {1..3}; do
        (
            cd "$BARF_ROOT"
            source src/lib/errors.sh
            source src/lib/log.sh
            source src/lib/config.sh
            source src/lib/core.sh
            source src/lib/issue.sh
            export ISSUES_DIR="$ISSUES_DIR"
            export LOG_FILE="$LOG_FILE"

            if issue_lock "001" 2>/dev/null; then
                sleep 0.05
                issue_unlock "001"
            fi
        ) &
    done

    # Wait for all processes
    wait

    # Ensure file is unlocked
    if [ -f "$ISSUES_DIR/001.md.working" ]; then
        mv "$ISSUES_DIR/001.md.working" "$ISSUES_DIR/001.md"
    fi

    # Clean any remaining locks
    rm -rf "$TEST_TMPDIR/.locks/001" 2>/dev/null || true

    # Check file content is intact
    [ -f "$ISSUES_DIR/001.md" ]
    local final_content
    final_content=$(cat "$ISSUES_DIR/001.md")
    [ "$final_content" = "$original_content" ]
}

@test "mkdir lock creation is atomic" {
    # This test verifies the atomicity property of mkdir
    create_test_issue "001"

    # First lock should succeed
    run issue_lock "001"
    [ "$status" -eq 0 ]

    # Lock directory should exist - need to check in TEST_TMPDIR
    [ -d "$TEST_TMPDIR/.locks/001" ]

    # Second attempt should fail immediately (atomic)
    run bash -c "cd '$TEST_TMPDIR' && mkdir .locks/001 2>/dev/null"
    [ "$status" -ne 0 ]  # Should fail

    # Cleanup
    issue_unlock "001"
}

@test "stale locks auto-cleaned via issue_lock_clean" {
    create_test_issue "001"

    # Create a stale lock (fake PID)
    mkdir -p "$TEST_TMPDIR/.locks/001"
    echo "999999" > "$TEST_TMPDIR/.locks/001/pid"  # Non-existent PID
    date -Iseconds > "$TEST_TMPDIR/.locks/001/timestamp" 2>/dev/null || date '+%Y-%m-%dT%H:%M:%S' > "$TEST_TMPDIR/.locks/001/timestamp"
    mv "$ISSUES_DIR/001.md" "$ISSUES_DIR/001.md.working"

    # Verify lock exists
    [ -d "$TEST_TMPDIR/.locks/001" ]
    [ -f "$ISSUES_DIR/001.md.working" ]

    # Test by calling issue_lock_clean directly (simulates check_incomplete_work)
    # Should return 0 (success) for stale lock
    run issue_lock_clean "001"
    [ "$status" -eq 0 ]

    # Verify lock was cleaned and file restored
    [ ! -d "$TEST_TMPDIR/.locks/001" ]
    [ -f "$ISSUES_DIR/001.md" ]
    [ ! -f "$ISSUES_DIR/001.md.working" ]
}

# ==================== Split Validation ====================

@test "issue_validate_split returns child count when children exist" {
    create_test_issue "001" "SPLIT"
    issue_update_metadata "001" "children" "001-1,001-2"
    create_test_issue "001-1" "NEW"
    create_test_issue "001-2" "NEW"

    run issue_validate_split "001"
    [ "$status" -eq 0 ]
    [ "$output" = "2" ]
}

@test "issue_validate_split fails when no children metadata" {
    create_test_issue "001" "SPLIT"

    run issue_validate_split "001"
    [ "$status" -eq 1 ]
}

@test "issue_validate_split fails when child file missing" {
    create_test_issue "001" "SPLIT"
    issue_update_metadata "001" "children" "001-1,001-2"
    create_test_issue "001-1" "NEW"
    # 001-2 intentionally not created

    run issue_validate_split "001"
    [ "$status" -eq 1 ]
}

@test "issue_validate_split handles single child" {
    create_test_issue "001" "SPLIT"
    issue_update_metadata "001" "children" "001-1"
    create_test_issue "001-1" "NEW"

    run issue_validate_split "001"
    [ "$status" -eq 0 ]
    [ "$output" = "1" ]
}

@test "issue_validate_split handles three children" {
    create_test_issue "001" "SPLIT"
    issue_update_metadata "001" "children" "001-1,001-2,001-3"
    create_test_issue "001-1" "NEW"
    create_test_issue "001-2" "NEW"
    create_test_issue "001-3" "NEW"

    run issue_validate_split "001"
    [ "$status" -eq 0 ]
    [ "$output" = "3" ]
}
