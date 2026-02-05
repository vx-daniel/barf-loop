#!/usr/bin/env bats
# Unit tests for lib/context.sh

load '../helpers/test_helper'

setup() {
    setup_test_env
    load_lib "output"
    load_lib "errors"
    load_lib "log"
    load_lib "config"
    load_lib "core"
    load_lib "issue"
    load_lib "context"
}

teardown() {
    cleanup_test_env
}

# Stream-json parsing
@test "context_parse_usage extracts tokens from stream-json" {
    cat > "$TEST_TMPDIR/output.json" <<'EOF'
{"type":"message_start","message":{"usage":{"input_tokens":100}}}
{"type":"content_block_delta","delta":{"text":"Hello"}}
{"type":"message_delta","usage":{"output_tokens":50}}
{"type":"message_start","message":{"usage":{"input_tokens":200,"cache_creation_input_tokens":1000,"cache_read_input_tokens":500}}}
EOF

    result=$(context_parse_usage "$TEST_TMPDIR/output.json")
    # Should return cache_creation + cache_read = 1000 + 500 = 1500
    [ "$result" -eq 1500 ]
}

@test "context_parse_usage handles missing cache fields" {
    cat > "$TEST_TMPDIR/output.json" <<'EOF'
{"type":"message_start","message":{"usage":{"input_tokens":100}}}
EOF

    result=$(context_parse_usage "$TEST_TMPDIR/output.json")
    [ "$result" -eq 0 ]
}

@test "context_parse_usage filters out subagent messages" {
    cat > "$TEST_TMPDIR/output.json" <<'EOF'
{"type":"message_start","parent_tool_use_id":null,"message":{"usage":{"cache_creation_input_tokens":1000,"cache_read_input_tokens":500}}}
{"type":"message_start","parent_tool_use_id":"tool_123","message":{"usage":{"cache_creation_input_tokens":9999,"cache_read_input_tokens":9999}}}
EOF

    result=$(context_parse_usage "$TEST_TMPDIR/output.json")
    # Should only count main context (parent_tool_use_id=null), not subagent
    [ "$result" -eq 1500 ]
}

@test "context_parse_usage returns last message usage" {
    cat > "$TEST_TMPDIR/output.json" <<'EOF'
{"type":"message_start","parent_tool_use_id":null,"message":{"usage":{"cache_creation_input_tokens":100,"cache_read_input_tokens":100}}}
{"type":"message_start","parent_tool_use_id":null,"message":{"usage":{"cache_creation_input_tokens":500,"cache_read_input_tokens":500}}}
EOF

    result=$(context_parse_usage "$TEST_TMPDIR/output.json")
    # Should return last main context message: 500 + 500 = 1000
    [ "$result" -eq 1000 ]
}

@test "context_parse_usage handles empty file" {
    touch "$TEST_TMPDIR/output.json"

    result=$(context_parse_usage "$TEST_TMPDIR/output.json")
    [ "$result" -eq 0 ]
}

# Threshold checking
@test "context_check_overflow returns 0 when under threshold" {
    # sonnet has 200000 limit, 75% = 150000 threshold
    run context_check_overflow 100000 "sonnet"
    [ "$status" -eq 0 ]
}

@test "context_check_overflow returns 1 when over threshold" {
    # sonnet has 200000 limit, 75% = 150000 threshold
    run context_check_overflow 160000 "sonnet"
    [ "$status" -eq 1 ]
}

@test "context_check_overflow returns 1 at exact threshold" {
    # sonnet has 200000 limit, 75% = 150000 threshold
    run context_check_overflow 150000 "sonnet"
    [ "$status" -eq 1 ]
}

@test "context_check_overflow uses custom CONTEXT_USAGE_PERCENT" {
    export CONTEXT_USAGE_PERCENT=50
    # sonnet 200000 * 50% = 100000 threshold
    run context_check_overflow 90000 "sonnet"
    [ "$status" -eq 0 ]

    run context_check_overflow 110000 "sonnet"
    [ "$status" -eq 1 ]
}

@test "context_check_overflow handles sonnet-1m high limit" {
    # sonnet-1m has 1000000 limit, 75% = 750000 threshold
    run context_check_overflow 700000 "sonnet-1m"
    [ "$status" -eq 0 ]

    run context_check_overflow 800000 "sonnet-1m"
    [ "$status" -eq 1 ]
}

# Split count tracking
@test "context_should_split returns 0 when under max splits" {
    create_test_issue "001" "IN_PROGRESS"

    run context_should_split "001"
    [ "$status" -eq 0 ]
}

@test "context_should_split returns 1 when at max splits" {
    create_test_issue_with_splits "001" "IN_PROGRESS" 3

    export MAX_AUTO_SPLITS=3
    run context_should_split "001"
    [ "$status" -eq 1 ]
}

@test "context_should_split returns 1 when over max splits" {
    create_test_issue_with_splits "001" "IN_PROGRESS" 5

    export MAX_AUTO_SPLITS=3
    run context_should_split "001"
    [ "$status" -eq 1 ]
}

# Context overflow handling
@test "context_handle_overflow returns split when under max" {
    create_test_issue "001" "IN_PROGRESS"
    export MAX_AUTO_SPLITS=3

    result=$(context_handle_overflow "001")
    [ "$result" = "split" ]
}

@test "context_handle_overflow returns escalate when at max splits" {
    create_test_issue_with_splits "001" "IN_PROGRESS" 3
    export MAX_AUTO_SPLITS=3

    result=$(context_handle_overflow "001")
    [ "$result" = "escalate" ]
}

@test "context_handle_overflow increments split_count" {
    create_test_issue "001" "IN_PROGRESS"
    export MAX_AUTO_SPLITS=3

    context_handle_overflow "001" > /dev/null

    # Re-parse the issue to check split_count
    issue_load "001"
    [ "$ISSUE_SPLIT_COUNT" -eq 1 ]
}

# Get usage percentage
@test "context_get_usage_percent calculates correctly" {
    result=$(context_get_usage_percent 150000 "sonnet")
    # 150000 / 200000 = 75%
    [ "$result" -eq 75 ]
}

@test "context_get_usage_percent handles zero" {
    result=$(context_get_usage_percent 0 "sonnet")
    [ "$result" -eq 0 ]
}

@test "context_get_usage_percent caps at 100" {
    result=$(context_get_usage_percent 300000 "sonnet")
    # Would be 150%, but should cap at 100
    [ "$result" -eq 100 ]
}

# Context status for display
@test "context_status_line shows usage" {
    result=$(context_status_line 100000 "sonnet")
    [[ "$result" == *"100000"* ]]
    [[ "$result" == *"200000"* ]]
    [[ "$result" == *"50%"* ]]
}

@test "context_status_line shows warning when high" {
    result=$(context_status_line 160000 "sonnet")
    [[ "$result" == *"THRESHOLD"* ]] || [[ "$result" == *"⚠"* ]]
}

@test "context_status_line includes progress bar" {
    result=$(context_status_line 100000 "sonnet")
    # Should contain progress bar characters
    [[ "$result" == *"█"* ]] || [[ "$result" == *"░"* ]] || [[ "$result" == *"["*"]"* ]]
}

@test "context_status_line includes spinner" {
    result=$(context_status_line 50000 "sonnet")
    # Should contain a spinner character
    [[ "$result" =~ ⠋|⠙|⠹|⠸|⠼|⠴|⠦|⠧|⠇|⠏ ]]
}

@test "context_status_line spinner animation cycles through frames" {
    # Call multiple times over 1 second and collect unique frames
    local frames_seen=()
    for i in {1..20}; do
        result=$(context_status_line 50000 "sonnet")
        if [[ "$result" =~ (⠋|⠙|⠹|⠸|⠼|⠴|⠦|⠧|⠇|⠏) ]]; then
            frames_seen+=("${BASH_REMATCH[1]}")
        fi
        sleep 0.05  # 50ms between samples
    done

    # Should see multiple different frames (not frozen on one)
    local unique_frames=$(printf '%s\n' "${frames_seen[@]}" | sort -u | wc -l)
    [ "$unique_frames" -ge 3 ]
}

@test "context_status_line includes tool name when provided" {
    result=$(context_status_line 50000 "sonnet" "Read")
    [[ "$result" =~ Read ]]
}

@test "context_status_line works without tool name" {
    result=$(context_status_line 50000 "sonnet" "")
    # Should still work, just without tool name
    [[ "$result" =~ "Context Size" ]]
    # Should not contain pipe separator when no tool name
    [[ ! "$result" =~ " | " ]]
}

# Stream monitoring
@test "context_monitor_stream passes through all input" {
    cat > "$TEST_TMPDIR/input.json" <<'EOF'
{"type":"message_start","message":{"usage":{"cache_creation_input_tokens":100}}}
{"type":"content_block_delta","delta":{"text":"Hello"}}
EOF

    result=$(cat "$TEST_TMPDIR/input.json" | context_monitor_stream "sonnet")
    # Should contain both lines
    [[ "$result" == *"message_start"* ]]
    [[ "$result" == *"content_block_delta"* ]]
}

@test "context_monitor_stream parses usage updates" {
    # This test verifies the stream monitor can parse usage objects
    # Display updates are tested separately since they depend on TTY
    cat > "$TEST_TMPDIR/input.json" <<'EOF'
{"type":"message_start","parent_tool_use_id":null,"message":{"usage":{"cache_creation_input_tokens":1000,"cache_read_input_tokens":500}}}
EOF

    # Should not crash and should pass through input
    result=$(cat "$TEST_TMPDIR/input.json" | context_monitor_stream "sonnet")
    [[ "$result" == *"cache_creation_input_tokens"* ]]
}

@test "context_monitor_stream handles malformed JSON gracefully" {
    cat > "$TEST_TMPDIR/input.json" <<'EOF'
{"type":"invalid_json"
{"type":"message_start","message":{"usage":{"cache_creation_input_tokens":100}}}
EOF

    # Should not crash on malformed line
    result=$(cat "$TEST_TMPDIR/input.json" | context_monitor_stream "sonnet" 2>/dev/null)
    [[ "$result" == *"invalid_json"* ]]
}

@test "context_monitor_stream signals overflow when threshold exceeded" {
    # Sonnet has 200k limit, 75% = 150k threshold (from default config)
    # Send usage that exceeds threshold
    cat > "$TEST_TMPDIR/input.json" <<'EOF'
{"type":"message_start","parent_tool_use_id":null,"message":{"usage":{"cache_creation_input_tokens":160000}}}
EOF

    # Capture exit code explicitly (allow non-zero)
    set +e
    cat "$TEST_TMPDIR/input.json" | context_monitor_stream "sonnet" "" >/dev/null 2>&1
    local exit_code=$?
    set -e

    # Should return 1 for overflow
    [ "$exit_code" -eq 1 ]
}

@test "context_monitor_stream does not signal when under threshold" {
    # Usage below 150k threshold
    cat > "$TEST_TMPDIR/input.json" <<'EOF'
{"type":"message_start","parent_tool_use_id":null,"message":{"usage":{"cache_creation_input_tokens":100000}}}
EOF

    # Should return 0 for success
    cat "$TEST_TMPDIR/input.json" | context_monitor_stream "sonnet" "" >/dev/null 2>&1
    local exit_code=$?

    [ "$exit_code" -eq 0 ]
}

@test "context_display_update formats status line" {
    # Non-TTY test - verifies formatting logic without output
    # Display happens on stderr only if TTY
    run context_display_update 100000 "sonnet"
    [ "$status" -eq 0 ]
}

@test "context_display_clear does not crash" {
    # Non-TTY test - should safely do nothing
    run context_display_clear
    [ "$status" -eq 0 ]
}
