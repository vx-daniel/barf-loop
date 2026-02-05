#!/bin/bash
# lib/context.sh - Context management and overflow handling (Tier 2)
set -Eeuo pipefail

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

# Monitor Claude stream output for context updates
# Parses usage objects in real-time and displays progressive updates
# Usage: claude ... | context_monitor_stream "$model" | tee "$log_file"
context_monitor_stream() {
    local model="$1"
    local last_context=0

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

        # Update display if context changed
        if [[ -n "$current_context" && "$current_context" -gt "$last_context" ]]; then
            last_context="$current_context"
            context_display_update "$current_context" "$model"
        fi
    done
}

# Display context update on same line (TTY only)
# Usage: context_display_update <tokens> <model>
context_display_update() {
    local current="$1"
    local model="$2"

    # Only display if stderr is a TTY
    if [[ -t 2 ]]; then
        local status
        status=$(context_status_line "$current" "$model")
        printf "\rINFO: %s" "$status" >&2
    fi
}

# Clear the context display line
# Call before other output to prevent conflicts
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
    local max_splits="${MAX_AUTO_SPLITS:-3}"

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
# Usage: context_get_usage_percent <current_tokens> <model>
context_get_usage_percent() {
    local current="$1"
    local model="$2"

    local limit
    limit=$(get_model_context_limit "$model")

    if [[ "$limit" -eq 0 ]]; then
        echo "0"
        return
    fi

    local percent=$(( current * 100 / limit ))

    # Cap at 100%
    if [[ "$percent" -gt 100 ]]; then
        percent=100
    fi

    echo "$percent"
}

# Generate context status line for display with progress bar
# Usage: context_status_line <current_tokens> <model>
context_status_line() {
    local current="$1"
    local model="$2"

    local limit percent threshold
    limit=$(get_model_context_limit "$model")
    percent=$(context_get_usage_percent "$current" "$model")
    threshold=$(get_context_threshold "$model")

    # Generate progress bar (20 characters wide)
    local bar_width=20
    local filled=$(( bar_width * percent / 100 ))
    local empty=$(( bar_width - filled ))

    # Color-code based on usage level (use colors from output.sh if available)
    local bar_color=""
    local reset_color=""
    if [[ -n "${GREEN:-}" ]]; then
        # Colors are available (defined in output.sh)
        if (( percent >= 75 )); then
            bar_color="$RED"
        elif (( percent >= 50 )); then
            bar_color="$YELLOW"
        else
            bar_color="$GREEN"
        fi
        reset_color="$RESET"
    fi

    # Build progress bar
    local progress_bar="${bar_color}"
    for ((i = 0; i < filled; i++)); do
        progress_bar+="█"
    done
    progress_bar+="${reset_color}"
    for ((i = 0; i < empty; i++)); do
        progress_bar+="░"
    done

    # Spinner animation (cycles through different states)
    local spinner_chars=("⠋" "⠙" "⠹" "⠸" "⠼" "⠴" "⠦" "⠧" "⠇" "⠏")
    local spinner_idx=$(( (SECONDS / 1) % 10 ))
    local spinner="${BOLD}${BLUE}${spinner_chars[$spinner_idx]}${RESET}"

    local status_line="$spinner Context Size: [$progress_bar] $current / $limit ($percent%)"

    # Add warning if over threshold
    if [[ "$current" -ge "$threshold" ]]; then
        local warning_color=""
        [[ -n "${RED:-}" ]] && warning_color="${BOLD}${RED}"
        status_line="$status_line ${warning_color}⚠ THRESHOLD${reset_color}"
    fi

    echo "$status_line"
}
