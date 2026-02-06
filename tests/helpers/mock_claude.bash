#!/usr/bin/env bash
# Mock Claude CLI for integration testing

# Mock Claude command that simulates successful execution
# Outputs minimal stream-json format to simulate real Claude
mock_claude_success() {
    function claude() {
        # Simulate minimal stream-json response with low token usage
        cat <<'EOF'
{"type":"message_start","message":{"id":"msg_test","model":"claude-sonnet-4","usage":{"input_tokens":1000,"output_tokens":100}}}
{"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}
{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Test response from mocked Claude"}}
{"type":"content_block_stop","index":0}
{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":100}}
{"type":"message_stop"}
EOF
    }
    export -f claude
}

# Mock Claude with high token usage to trigger context overflow
mock_claude_overflow() {
    function claude() {
        # Return high input token count to trigger overflow detection
        cat <<'EOF'
{"type":"message_start","message":{"id":"msg_overflow","model":"claude-sonnet-4","usage":{"input_tokens":180000,"output_tokens":50}}}
{"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}
{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Overflow response"}}
{"type":"content_block_stop","index":0}
{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":50}}
{"type":"message_stop"}
EOF
    }
    export -f claude
}

# Mock Claude execution failure
mock_claude_failure() {
    function claude() {
        echo '{"type":"error","error":{"type":"api_error","message":"Mock API error"}}' >&2
        return 1
    }
    export -f claude
}

# Mock Claude that creates a plan file
# Usage: mock_claude_create_plan "001"
mock_claude_create_plan() {
    local issue_id="$1"
    function claude() {
        # Create plan file to simulate plan mode success
        mkdir -p plans
        cat > "plans/${issue_id}.md" <<EOF
# Implementation Plan: Issue ${issue_id}

## Analysis
Mock plan created by test helper.

## Implementation Steps
1. Step 1
2. Step 2
3. Step 3

## Verification
- Test 1
- Test 2
EOF
        # Output success response
        cat <<'RESPONSE'
{"type":"message_start","message":{"id":"msg_plan","model":"claude-sonnet-4","usage":{"input_tokens":2000,"output_tokens":200}}}
{"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}
{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Plan created successfully"}}
{"type":"content_block_stop","index":0}
{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":200}}
{"type":"message_stop"}
RESPONSE
    }
    export -f claude
}

# Mock Claude with custom JSON stream output
# Usage: mock_claude_with_output "custom json lines"
mock_claude_with_output() {
    local custom_output="$1"
    function claude() {
        echo "$custom_output"
    }
    export -f claude
}

# Mock Claude with specific token counts
# Usage: mock_claude_with_tokens 5000 200
mock_claude_with_tokens() {
    local input_tokens="${1:-1000}"
    local output_tokens="${2:-100}"
    function claude() {
        cat <<EOF
{"type":"message_start","message":{"id":"msg_tokens","model":"claude-sonnet-4","usage":{"input_tokens":${input_tokens},"output_tokens":${output_tokens}}}}
{"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}
{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Response with ${input_tokens} input tokens"}}
{"type":"content_block_stop","index":0}
{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":${output_tokens}}}
{"type":"message_stop"}
EOF
    }
    export -f claude
}

# Remove Claude mock
unmock_claude() {
    unset -f claude 2>/dev/null || true
}

# Helper: Check if Claude is mocked
is_claude_mocked() {
    declare -f claude &>/dev/null
}

# Mock Claude that hangs indefinitely
mock_claude_hang() {
    function claude() {
        echo '{"type":"message_start","message":{"id":"msg_hang","model":"claude-sonnet-4","usage":{"input_tokens":100,"output_tokens":0}}}' >&2
        sleep 999999
    }
    export -f claude
}

# Mock Claude with configurable delay
# Usage: mock_claude_delay 5  # Delays 5 seconds before completing
mock_claude_delay() {
    local delay="${1:-10}"
    function claude() {
        echo '{"type":"message_start","message":{"id":"msg_delay","model":"claude-sonnet-4","usage":{"input_tokens":100,"output_tokens":50}}}' >&2
        sleep "$delay"
        cat <<'EOF'
{"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}
{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Delayed response"}}
{"type":"content_block_stop","index":0}
{"type":"message_delta","delta":{"stop_reason":"end_turn"},"usage":{"output_tokens":50}}
{"type":"message_stop"}
EOF
    }
    export -f claude
}
