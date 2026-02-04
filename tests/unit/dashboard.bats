#!/usr/bin/env bats
# Unit tests for lib/dashboard.sh

load '../helpers/test_helper'

setup() {
    setup_test_env
    load_lib "errors"
    load_lib "log"
    load_lib "config"
    load_lib "core"
    load_lib "issue"
    load_lib "dashboard"
}

teardown() {
    cleanup_test_env
}

# Progress bar rendering
@test "render_progress_bar 0% shows empty bar" {
    result=$(render_progress_bar 0 10)
    [ "$result" = "░░░░░░░░░░" ]
}

@test "render_progress_bar 100% shows full bar" {
    result=$(render_progress_bar 100 10)
    [ "$result" = "██████████" ]
}

@test "render_progress_bar 50% shows half bar" {
    result=$(render_progress_bar 50 10)
    [ "$result" = "█████░░░░░" ]
}

@test "render_progress_bar 33% shows third bar" {
    result=$(render_progress_bar 33 10)
    [ "$result" = "███░░░░░░░" ]
}

@test "render_progress_bar handles custom width" {
    result=$(render_progress_bar 50 20)
    [ "$result" = "██████████░░░░░░░░░░" ]
}

@test "render_progress_bar clamps to 100%" {
    result=$(render_progress_bar 150 10)
    [ "$result" = "██████████" ]
}

@test "render_progress_bar handles negative as 0%" {
    result=$(render_progress_bar -10 10)
    [ "$result" = "░░░░░░░░░░" ]
}

# Issue counting
@test "count_issues_by_state counts NEW issues" {
    create_test_issue "001" "NEW"
    create_test_issue "002" "NEW"
    create_test_issue "003" "PLANNED"

    result=$(count_issues_by_state "NEW")
    [ "$result" -eq 2 ]
}

@test "count_issues_by_state counts COMPLETED issues" {
    create_test_issue "001" "COMPLETED"
    create_test_issue "002" "IN_PROGRESS"
    create_test_issue "003" "COMPLETED"

    result=$(count_issues_by_state "COMPLETED")
    [ "$result" -eq 2 ]
}

@test "count_issues_by_state returns 0 for no matches" {
    create_test_issue "001" "NEW"

    result=$(count_issues_by_state "COMPLETED")
    [ "$result" -eq 0 ]
}

@test "count_issues_by_state handles empty directory" {
    result=$(count_issues_by_state "NEW")
    [ "$result" -eq 0 ]
}

# Total issue counting
@test "count_total_issues counts all issues" {
    create_test_issue "001" "NEW"
    create_test_issue "002" "PLANNED"
    create_test_issue "003" "COMPLETED"

    result=$(count_total_issues)
    [ "$result" -eq 3 ]
}

@test "count_total_issues excludes TEMPLATE" {
    create_test_issue "001" "NEW"
    # Create a template file
    echo "---" > "$ISSUES_DIR/TEMPLATE.md"
    echo "id=XXX" >> "$ISSUES_DIR/TEMPLATE.md"
    echo "---" >> "$ISSUES_DIR/TEMPLATE.md"

    result=$(count_total_issues)
    [ "$result" -eq 1 ]
}

# Progress percentage
@test "calculate_progress returns 0 for no issues" {
    result=$(calculate_progress)
    [ "$result" -eq 0 ]
}

@test "calculate_progress returns 100 for all completed" {
    create_test_issue "001" "COMPLETED"
    create_test_issue "002" "COMPLETED"

    result=$(calculate_progress)
    [ "$result" -eq 100 ]
}

@test "calculate_progress returns 50 for half completed" {
    create_test_issue "001" "COMPLETED"
    create_test_issue "002" "NEW"

    result=$(calculate_progress)
    [ "$result" -eq 50 ]
}

# PROGRESS.md generation
@test "generate_progress_md creates file" {
    create_test_issue "001" "NEW"
    create_test_issue "002" "COMPLETED"

    generate_progress_md

    [ -f "$PROGRESS_FILE" ]
}

@test "generate_progress_md includes header" {
    create_test_issue "001" "NEW"

    generate_progress_md

    grep -q "# Progress Dashboard" "$PROGRESS_FILE"
}

@test "generate_progress_md includes progress bar" {
    create_test_issue "001" "COMPLETED"
    create_test_issue "002" "NEW"

    generate_progress_md

    # Should contain filled and empty blocks
    grep -q "█" "$PROGRESS_FILE"
    grep -q "░" "$PROGRESS_FILE"
}

@test "generate_progress_md includes state counts" {
    create_test_issue "001" "NEW"
    create_test_issue "002" "PLANNED"
    create_test_issue "003" "COMPLETED"

    generate_progress_md

    grep -q "NEW.*1" "$PROGRESS_FILE"
    grep -q "PLANNED.*1" "$PROGRESS_FILE"
    grep -q "COMPLETED.*1" "$PROGRESS_FILE"
}

@test "generate_progress_md includes issue list" {
    create_test_issue "001" "IN_PROGRESS" "Test Issue One"

    generate_progress_md

    grep -q "001" "$PROGRESS_FILE"
    grep -q "Test Issue One" "$PROGRESS_FILE"
}

# Status output formats
@test "show_status_markdown outputs markdown" {
    create_test_issue "001" "NEW"

    run show_status_markdown

    [ "$status" -eq 0 ]
    [[ "$output" == *"# Progress Dashboard"* ]]
}

@test "show_status_text outputs plain text" {
    create_test_issue "001" "NEW"

    run show_status_text

    [ "$status" -eq 0 ]
    [[ "$output" == *"Progress:"* ]]
}

@test "show_status_json outputs valid JSON" {
    create_test_issue "001" "NEW"
    create_test_issue "002" "COMPLETED"

    run show_status_json

    [ "$status" -eq 0 ]
    # Validate JSON with jq
    echo "$output" | jq . > /dev/null
}

@test "show_status_json includes counts" {
    create_test_issue "001" "NEW"
    create_test_issue "002" "COMPLETED"

    result=$(show_status_json)

    [ "$(echo "$result" | jq '.counts.NEW')" -eq 1 ]
    [ "$(echo "$result" | jq '.counts.COMPLETED')" -eq 1 ]
}

@test "show_status_json includes progress percentage" {
    create_test_issue "001" "COMPLETED"
    create_test_issue "002" "NEW"

    result=$(show_status_json)

    [ "$(echo "$result" | jq '.progress_percent')" -eq 50 ]
}
