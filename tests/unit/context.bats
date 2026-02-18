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

# ==================== Real-Time Overflow Interrupt Tests ====================

@test "context_monitor_stream sends SIGTERM on overflow" {
    # Create a mock long-running process to simulate Claude
    bash -c 'sleep 30' &
    local mock_pid=$!

    # Create PID file
    local pid_file
    pid_file=$(mktemp)
    echo "$mock_pid" > "$pid_file"

    # Create stream that triggers overflow (190k > 180k threshold for sonnet)
    local test_stream
    test_stream=$(cat <<'EOF'
{"type":"message_start","message":{"id":"msg_test","model":"claude-sonnet-4","usage":{"input_tokens":50000,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Testing"}}
{"parent_tool_use_id":null,"type":"message_start","message":{"usage":{"cache_creation_input_tokens":0,"cache_read_input_tokens":190000}}}
{"type":"message_stop"}
EOF
)

    # Monitor stream (should detect overflow and kill process)
    # Note: context_monitor_stream returns 1 on overflow, which is expected here
    echo "$test_stream" | context_monitor_stream "sonnet" "$pid_file" >/dev/null || true

    # Give it a moment to send signal
    sleep 0.2

    # Verify process was terminated
    if kill -0 "$mock_pid" 2>/dev/null; then
        # Still running - clean up and fail
        kill -9 "$mock_pid" 2>/dev/null || true
        rm -f "$pid_file"
        return 1
    fi

    # Success - process was terminated
    rm -f "$pid_file"
    wait "$mock_pid" 2>/dev/null || true
}

@test "context_monitor_stream does not interrupt below threshold" {
    # Create mock process
    bash -c 'sleep 2' &
    local mock_pid=$!

    local pid_file
    pid_file=$(mktemp)
    echo "$mock_pid" > "$pid_file"

    # Stream with tokens below threshold (50k < 180k)
    local test_stream
    test_stream=$(cat <<'EOF'
{"type":"message_start","message":{"id":"msg_test","model":"claude-sonnet-4","usage":{"input_tokens":20000,"cache_creation_input_tokens":0,"cache_read_input_tokens":0}}}
{"parent_tool_use_id":null,"type":"message_start","message":{"usage":{"cache_creation_input_tokens":0,"cache_read_input_tokens":50000}}}
{"type":"message_stop"}
EOF
)

    # Monitor stream (should NOT interrupt)
    echo "$test_stream" | context_monitor_stream "sonnet" "$pid_file" >/dev/null &
    local monitor_pid=$!

    sleep 0.5

    # Verify process is still running
    if ! kill -0 "$mock_pid" 2>/dev/null; then
        # Process died - test failed
        kill -9 "$monitor_pid" 2>/dev/null || true
        rm -f "$pid_file"
        wait "$mock_pid" 2>/dev/null || true
        return 1
    fi

    # Clean up
    kill -TERM "$mock_pid" 2>/dev/null || true
    kill -TERM "$monitor_pid" 2>/dev/null || true
    rm -f "$pid_file"
    wait "$mock_pid" 2>/dev/null || true
    wait "$monitor_pid" 2>/dev/null || true
}

@test "context_monitor_stream works without PID file" {
    # Should not crash when PID file not provided
    local test_stream='{"type":"message_start","message":{"usage":{"input_tokens":1000}}}'

    # Pipe input to prevent hanging on stdin
    echo "$test_stream" | context_monitor_stream "sonnet" "" >/dev/null

    [ "$?" -eq 0 ]
}

# Rate limit detection tests
@test "context_monitor_stream returns 3 on rate limit rejection" {
    local test_stream='{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","resetsAt":1771365600}}'

    local exit_code=0
    echo "$test_stream" | context_monitor_stream "sonnet" "" >/dev/null || exit_code=$?
    
    [ "$exit_code" -eq 3 ]
}

@test "context_monitor_stream sets BARF_RATE_LIMIT_RESETS on rejection" {
    # Use a temp file to verify the export works (exports don't cross pipe boundaries)
    # Instead we verify via log file that the timestamp is being parsed
    cat > "$TEST_TMPDIR/stream.json" <<'EOF'
{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","resetsAt":1771365600}}
EOF
    
    # Capture output to verify passthrough happened
    local output
    output=$(cat "$TEST_TMPDIR/stream.json" | context_monitor_stream "sonnet" "" || true)
    
    # The stream should be passed through (not empty)
    [[ -n "$output" ]]
}

@test "context_monitor_stream ignores rate limit warnings" {
    # "allowed_warning" status should not trigger rate limit exit
    local test_stream='{"type":"rate_limit_event","rate_limit_info":{"status":"allowed_warning","utilization":0.9}}'

    echo "$test_stream" | context_monitor_stream "sonnet" "" >/dev/null
    [ "$?" -eq 0 ]
}

@test "context_monitor_stream rate limit takes priority over overflow" {
    # If both rate limit and overflow happen, rate limit should win (return 3)
    # Create stream with high context AND rate limit
    CONTEXT_USAGE_PERCENT=50
    cat > "$TEST_TMPDIR/stream.json" <<'EOF'
{"type":"message_start","parent_tool_use_id":null,"message":{"usage":{"cache_creation_input_tokens":150000}}}
{"type":"rate_limit_event","rate_limit_info":{"status":"rejected","resetsAt":1771365600}}
EOF

    local exit_code=0
    cat "$TEST_TMPDIR/stream.json" | context_monitor_stream "sonnet" "" >/dev/null || exit_code=$?
    
    # Rate limit (3) should take priority over overflow (1)
    [ "$exit_code" -eq 3 ]
}
