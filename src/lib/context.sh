#!/bin/bash
# lib/context.sh - Context management and overflow handling (Tier 2)
set -Eeuo pipefail

# Source constants
source "${BASH_SOURCE%/*}/constants.sh"

# Parse token usage from Claude stream-json output
# Returns: total context size (cache_creation + cache_read tokens)
# Usage: context_parse_usage "/path/to/output.json"
context_parse_usage() {
    local log_file="$1"

    # Handle empty or missing file
    if [[ ! -s "$log_file" ]]; then
        echo "0"
        return
    fi

    # Parse stream-json: filter main context only (parent_tool_use_id == null)
    # Get last message's usage, sum cache tokens
    local result
    result=$(jq -s '
        map(select(
            (.parent_tool_use_id == null or .parent_tool_use_id == "null")
            and .message.usage
        ))
        | if length == 0 then null else last end
        | if . == null then 0
          else .message.usage
            | ((.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0))
          end
    ' "$log_file" 2>/dev/null || echo "0")

    echo "${result:-0}"
}

# Background spinner animation process
#
# Continuously redraws status line for smooth spinner animation.
# Runs in background, polling temp files for context updates.
#
# Arguments:
#   $1 - Model name (e.g., "opus", "sonnet")
#   $2 - Context file path (temp file with current token count)
#
# Side effects:
#   - Reads from context_file and tool_file every 100ms
#   - Calls context_display_update to refresh display
#   - Runs until context_file is deleted
#
_context_spinner_loop() {
    local model="$1"
    local context_file="$2"
    local tool_file="${context_file}.tool"

    while [[ -f "$context_file" ]]; do
        if [[ -s "$context_file" ]]; then
            local current tool_name
            current=$(cat "$context_file" 2>/dev/null || echo "0")
            tool_name=$(cat "$tool_file" 2>/dev/null || echo "")

            if [[ "$current" -gt 0 ]]; then
                context_display_update "$current" "$model" "$tool_name"
            fi
        fi
        sleep 0.1  # 100ms refresh rate for smooth spinner animation
    done
}

# Monitor Claude stream output for context updates
# Parses usage objects in real-time and displays progressive updates
# Usage: claude ... | context_monitor_stream "$model" [claude_pid_file] | tee "$log_file"
# Returns: 0=success, 1=overflow detected and interrupted
context_monitor_stream() {
    local model="$1"
    local claude_pid_file="${2:-}"
    local last_context=0
    local current_tool=""
    local overflow_detected=false

    # Create temp files for spinner process communication
    local context_file tool_file
    context_file=$(mktemp)
    tool_file="${context_file}.tool"
    trap "rm -f '$context_file' '$tool_file'" EXIT

    # Initialize tool file
    echo "" > "$tool_file"

    # Start background spinner animation (only if TTY)
    local spinner_pid=""
    if [[ -t 2 ]]; then
        _context_spinner_loop "$model" "$context_file" &
        spinner_pid=$!
    fi

    while IFS= read -r line; do
        # Pass through all lines to stdout (for tee/logging)
        echo "$line"

        # Try to parse usage from this line
        local current_context
        current_context=$(echo "$line" | jq -r '
            select(
                (.parent_tool_use_id == null or .parent_tool_use_id == "null")
                and .message.usage
            )
            | .message.usage
            | ((.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0))
        ' 2>/dev/null || echo "")

        # Extract tool name from assistant messages (tool_use blocks)
        local tool_name
        tool_name=$(echo "$line" | jq -r '
            select(.type == "assistant" and .message.content != null)
            | .message.content[]?
            | select(.type == "tool_use")
            | .name
        ' 2>/dev/null | head -1 || echo "")

        # Update current tool name if found
        if [[ -n "$tool_name" ]]; then
            current_tool="$tool_name"
            echo "$current_tool" > "$tool_file"
        fi

        # Update context value for spinner process
        if [[ -n "$current_context" && "$current_context" -gt "$last_context" ]]; then
            last_context="$current_context"
            echo "$last_context" > "$context_file"

            # Check for threshold overflow in real-time
            if [[ "$overflow_detected" == false ]]; then
                local threshold
                threshold=$(get_context_threshold "$model")

                if [[ "$last_context" -ge "$threshold" ]]; then
                    overflow_detected=true

                    # Interrupt Claude if PID available
                    if [[ -n "$claude_pid_file" && -f "$claude_pid_file" ]]; then
                        local claude_pid
                        claude_pid=$(cat "$claude_pid_file" 2>/dev/null || echo "")

                        if [[ -n "$claude_pid" ]] && kill -0 "$claude_pid" 2>/dev/null; then
                            # Send SIGTERM for clean shutdown
                            kill -TERM "$claude_pid" 2>/dev/null || true
                        fi
                    fi
                fi
            fi
        fi
    done

    # Cleanup: stop spinner and remove temp files
    if [[ -n "$spinner_pid" ]]; then
        rm -f "$context_file" "$tool_file"
        wait "$spinner_pid" 2>/dev/null || true
    fi

    # Return overflow status
    if [[ "$overflow_detected" == true ]]; then
        return 1
    fi
    return 0
}

# Display context update on same line (TTY only)
#
# Outputs a status line with progress bar and context size.
# Only displays when stderr is a TTY (terminal).
#
# Arguments:
#   $1 - Current token count
#   $2 - Model name
#   $3 - Tool name (optional)
#
# Side effects:
#   - Writes to stderr with \r (carriage return) for in-place update
#
# Examples:
#   context_display_update 50000 "sonnet" "Read"
#
context_display_update() {
    local current="$1"
    local model="$2"
    local tool_name="${3:-}"

    # Only display if stderr is a TTY
    if [[ -t 2 ]]; then
        local status
        status=$(context_status_line "$current" "$model" "$tool_name")
        printf "\r%s" "$status" >&2
    fi
}

# Clear the context display line
#
# Clears any spinner/status line output to prevent conflicts with other output.
# Call before printing to stdout/stderr after monitoring.
#
# Side effects:
#   - Writes ANSI escape sequence to stderr (if TTY)
#
# Examples:
#   context_display_clear
#
context_display_clear() {
    if [[ -t 2 ]]; then
        printf "\r\033[K" >&2
    fi
}

# Check if context usage exceeds threshold
# Returns: 0 if under threshold, 1 if at or over threshold
# Usage: context_check_overflow <current_tokens> <model>
context_check_overflow() {
    local current="$1"
    local model="$2"

    local threshold
    threshold=$(get_context_threshold "$model")

    if [[ "$current" -ge "$threshold" ]]; then
        return 1
    fi
    return 0
}

# Check if issue can still be split (under max splits)
# Returns: 0 if can split, 1 if at/over max
# Usage: context_should_split <issue_id>
context_should_split() {
    local issue_id="$1"
    local max_splits="${MAX_AUTO_SPLITS:-$DEFAULT_MAX_AUTO_SPLITS}"

    # Load issue to get current split count
    issue_load "$issue_id"
    local current_splits="${ISSUE_SPLIT_COUNT:-0}"

    if [[ "$current_splits" -ge "$max_splits" ]]; then
        return 1
    fi
    return 0
}

# Handle context overflow - decide split or escalate
# Returns: "split" or "escalate"
# Usage: context_handle_overflow <issue_id>
context_handle_overflow() {
    local issue_id="$1"

    if context_should_split "$issue_id"; then
        # Increment split count
        issue_increment_split_count "$issue_id"
        echo "split"
    else
        echo "escalate"
    fi
}

# Calculate usage percentage of model limit
#
# Computes percentage of context used relative to model's maximum.
# Capped at 100%.
#
# Arguments:
#   $1 - Current token count
#   $2 - Model name
#
# Returns:
#   0 (success)
#
# Outputs:
#   Percentage as integer (0-100) to stdout
#
# Examples:
#   percent=$(context_get_usage_percent 50000 "sonnet")
#
context_get_usage_percent() {
    local current="$1"
    local model="$2"

    local limit
    limit=$(get_model_context_limit "$model")

    if [[ "$limit" -eq 0 ]]; then
        echo "0"
        return
    fi

    local percent=$(( current * PERCENT_MULTIPLIER / limit ))

    # Cap at 100%
    if [[ "$percent" -gt "$MAX_PERCENT_VALUE" ]]; then
        percent="$MAX_PERCENT_VALUE"
    fi

    echo "$percent"
}

# Generate context status line for display with progress bar
#
# Builds formatted status line with animated spinner, progress bar,
# token usage, and optional tool name. Color-coded by usage level.
#
# Arguments:
#   $1 - Current token count
#   $2 - Model name
#   $3 - Tool name (optional)
#
# Returns:
#   0 (success)
#
# Outputs:
#   Formatted status line with ANSI colors to stdout
#
# Examples:
#   status=$(context_status_line 50000 "sonnet" "Read")
#
context_status_line() {
    local current="$1"
    local model="$2"
    local tool_name="${3:-}"

    local limit percent threshold
    limit=$(get_model_context_limit "$model")
    percent=$(context_get_usage_percent "$current" "$model")
    threshold=$(get_context_threshold "$model")

    # Generate progress bar (20 characters wide)
    local bar_width="$CONTEXT_BAR_WIDTH"
    local filled=$(( bar_width * percent / PERCENT_DIVISOR ))
    local empty=$(( bar_width - filled ))

    # Color-code based on usage level (use colors from output.sh if available)
    local bar_color=""
    local reset_color=""
    if [[ -n "${GREEN:-}" ]]; then
        # Colors are available (defined in output.sh)
        if (( percent >= CONTEXT_DANGER_THRESHOLD_PCT )); then
            bar_color="$RED"
        elif (( percent >= CONTEXT_WARNING_THRESHOLD_PCT )); then
            bar_color="$YELLOW"
        else
            bar_color="$GREEN"
        fi
        reset_color="$RESET"
    fi

    # Build progress bar with caution zone (40-60% positions always show ▒ background)
    local progress_bar="${bar_color}"
    for ((i = 0; i < bar_width; i++)); do
        if (( i < filled )); then
            # Filled portion
            progress_bar+="█"
        else
            # Empty portion - check if position is in caution zone (40-60% of bar width)
            local percent_pos=$(( i * PERCENT_MULTIPLIER / bar_width ))
            if (( percent_pos >= CONTEXT_CAUTION_START_PCT && percent_pos < CONTEXT_CAUTION_END_PCT )); then
                progress_bar+="${reset_color}▒"
            else
                progress_bar+="${reset_color}░"
            fi
        fi
    done
    progress_bar+="${reset_color}"

    # Spinner animation (cycles every 100ms for smooth animation)
    local spinner_chars=("⠋" "⠙" "⠹" "⠸" "⠼" "⠴" "⠦" "⠧" "⠇" "⠏")
    local spinner_idx=0

    # Try nanosecond precision (Linux), fallback to random on unsupported systems
    if ns=$(date +%s%N 2>/dev/null) && [[ "$ns" != *"N"* ]]; then
        # Convert nanoseconds to deciseconds (100ms) and get frame index (0-9)
        spinner_idx=$(( ns / NS_TO_DECISECONDS_DIVISOR % SPINNER_FRAME_COUNT ))
    else
        # Fallback for systems without nanosecond support (macOS)
        spinner_idx=$(( RANDOM % 10 ))
    fi

    local spinner="${BOLD}${YELLOW}${spinner_chars[$spinner_idx]} ${RESET}"

    local status_line="Context Size: [$progress_bar] $current / $limit ($percent%)"

    # Append tool name if available
    if [[ -n "$tool_name" ]]; then
        # status_line="$status_line | ${BOLD}${tool_name}${RESET}"
        status_line="${BOLD}${BLUE}${tool_name}${RESET} | $status_line"

    fi

    # Add warning if over threshold
    if [[ "$current" -ge "$threshold" ]]; then
        local warning_color=""
        [[ -n "${RED:-}" ]] && warning_color="${BOLD}${RED}"
        status_line="$status_line ${warning_color}THRESHOLD${reset_color}"
    fi

    echo "$spinner $status_line"
}
