#!/bin/bash
# lib/issue.sh - Issue file parser, state machine, and auto-selection (Tier 2)
set -Eeuo pipefail

# Valid state transitions
declare -gA VALID_TRANSITIONS=(
    ["NEW"]="INTERVIEWED PLANNED"
    ["INTERVIEWED"]="PLANNED"
    ["PLANNED"]="IN_PROGRESS STUCK SPLIT"
    ["IN_PROGRESS"]="COMPLETED STUCK SPLIT"
    ["STUCK"]="PLANNED SPLIT"
    ["SPLIT"]="COMPLETED"
    ["COMPLETED"]=""
)

# Global variables for parsed frontmatter
declare -g ISSUE_ID=""
declare -g ISSUE_TITLE=""
declare -g ISSUE_STATE=""
declare -g ISSUE_PARENT=""
declare -g ISSUE_CHILDREN=""
declare -g ISSUE_CREATED=""
declare -g ISSUE_UPDATED=""
declare -g ISSUE_SPLIT_COUNT=""

# ==================== Frontmatter Parsing ====================

# Parse KEY=VALUE frontmatter from issue file
# Sets global ISSUE_* variables
issue_parse_frontmatter() {
    local file="$1"
    local in_frontmatter=false

    # Reset globals
    ISSUE_ID=""
    ISSUE_TITLE=""
    ISSUE_STATE=""
    ISSUE_PARENT=""
    ISSUE_CHILDREN=""
    ISSUE_CREATED=""
    ISSUE_UPDATED=""
    ISSUE_SPLIT_COUNT=""

    while IFS= read -r line; do
        if [[ "$line" == "---" ]]; then
            if $in_frontmatter; then
                break  # End of frontmatter
            fi
            in_frontmatter=true
            continue
        fi

        if $in_frontmatter && [[ "$line" =~ ^([a-z_]+)=(.*)$ ]]; then
            local key="${BASH_REMATCH[1]}"
            local value="${BASH_REMATCH[2]}"

            case "$key" in
                id) ISSUE_ID="$value" ;;
                title) ISSUE_TITLE="$value" ;;
                state)
                    # Normalize common typos/variants
                    case "$value" in
                        COMPLETE) ISSUE_STATE="COMPLETED" ;;
                        *) ISSUE_STATE="$value" ;;
                    esac
                    ;;
                parent) ISSUE_PARENT="$value" ;;
                children) ISSUE_CHILDREN="$value" ;;
                created) ISSUE_CREATED="$value" ;;
                updated) ISSUE_UPDATED="$value" ;;
                split_count) ISSUE_SPLIT_COUNT="$value" ;;
            esac
        fi
    done < "$file"
}

# Get content after frontmatter
issue_get_content() {
    local file="$1"
    local in_frontmatter=false
    local past_frontmatter=false

    while IFS= read -r line; do
        if [[ "$line" == "---" ]]; then
            if $in_frontmatter; then
                past_frontmatter=true
                continue
            fi
            in_frontmatter=true
            continue
        fi

        if $past_frontmatter; then
            echo "$line"
        fi
    done < "$file"
}

# ==================== Issue Getters ====================

# Check if issue file exists
issue_exists() {
    local id="$1"
    local path
    path=$(get_issue_path "$id")
    [[ -f "$path" ]]
}

# Get issue state
issue_get_state() {
    local id="$1"
    local path
    path=$(get_issue_path "$id")
    issue_parse_frontmatter "$path"
    echo "$ISSUE_STATE"
}

# Get split count
issue_get_split_count() {
    local id="$1"
    local path
    path=$(get_issue_path "$id")
    issue_parse_frontmatter "$path"
    echo "${ISSUE_SPLIT_COUNT:-0}"
}

# Increment split count
issue_increment_split_count() {
    local id="$1"
    local current
    current=$(issue_get_split_count "$id")
    local new_count=$((current + 1))
    issue_update_metadata "$id" "split_count" "$new_count"
}

# ==================== Issue Setters ====================

# Set issue state
issue_set_state() {
    local id="$1"
    local new_state="$2"
    issue_update_metadata "$id" "state" "$new_state"
}

# Update specific metadata field
issue_update_metadata() {
    local id="$1"
    local key="$2"
    local value="$3"
    local path
    path=$(get_issue_path "$id")

    local tmpfile
    tmpfile=$(mktemp)
    local frontmatter_count=0
    local found_key=false
    local today
    today=$(date +%Y-%m-%d)

    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" == "---" ]]; then
            frontmatter_count=$((frontmatter_count + 1))

            if ((frontmatter_count == 2)); then
                # End of frontmatter - add key if not found
                if ! $found_key; then
                    echo "${key}=${value}" >> "$tmpfile"
                fi
            fi
            echo "$line" >> "$tmpfile"
            continue
        fi

        if ((frontmatter_count == 1)); then
            # Inside frontmatter
            if [[ "$line" =~ ^${key}= ]]; then
                echo "${key}=${value}" >> "$tmpfile"
                found_key=true
            elif [[ "$line" =~ ^updated= ]]; then
                echo "updated=${today}" >> "$tmpfile"
            else
                echo "$line" >> "$tmpfile"
            fi
        else
            # Outside frontmatter
            echo "$line" >> "$tmpfile"
        fi
    done < "$path"

    mv "$tmpfile" "$path"
}

# ==================== State Machine ====================

# Check if state transition is valid
state_can_transition() {
    local from="$1"
    local to="$2"
    local valid="${VALID_TRANSITIONS[$from]:-}"

    [[ " $valid " =~ " $to " ]]
}

# Perform state transition (die on invalid)
state_transition() {
    local id="$1"
    local new_state="$2"
    local current_state
    current_state=$(issue_get_state "$id")

    if ! state_can_transition "$current_state" "$new_state"; then
        die "$EXIT_GENERAL_ERROR" "Invalid state transition: $current_state → $new_state (issue $id)"
    fi

    issue_set_state "$id" "$new_state"
    log_info "Issue $id: $current_state → $new_state"
}

# ==================== Auto-Selection ====================

# Find first issue by state
find_first_issue_by_state() {
    local target_state="$1"
    local issues_dir="${ISSUES_DIR:-issues}"

    for file in "$issues_dir"/*.md; do
        [[ -f "$file" ]] || continue
        # Skip locked files
        [[ "$file" == *.working ]] && continue

        issue_parse_frontmatter "$file"

        # Skip parents with incomplete children (prioritize leaves)
        if [[ -n "$ISSUE_CHILDREN" && "$ISSUE_STATE" == "SPLIT" ]]; then
            continue
        fi

        if [[ "$ISSUE_STATE" == "$target_state" ]]; then
            echo "$ISSUE_ID"
            return 0
        fi
    done

    return 1
}

# Auto-select next issue to work on
auto_select_issue() {
    local mode="$1"
    local issues_dir="${ISSUES_DIR:-issues}"

    # Mode-specific priority order
    local states
    if [[ "$mode" == "plan" ]]; then
        # Plan mode: only select NEW issues (not yet planned)
        states="NEW"
    else
        # Build mode: IN_PROGRESS (resume) → PLANNED (ready) → NEW (unplanned fallback)
        states="IN_PROGRESS PLANNED NEW"
    fi

    for state in $states; do
        local issue
        if issue=$(find_first_issue_by_state "$state"); then
            echo "$issue" 
            return 0
        fi
    done

    if [[ "$mode" == "plan" ]]; then
        die "$EXIT_ISSUE_NOT_FOUND" "No NEW issues to plan

Check $issues_dir/ for available issues.
All issues may already be PLANNED or COMPLETED."
    else
        die "$EXIT_ISSUE_NOT_FOUND" "No issues available to work on

Check $issues_dir/ for available issues.
All issues may be COMPLETED or STUCK."
    fi
}

# ==================== File Locking ====================

# Lock issue for exclusive access
issue_lock() {
    local id="$1"
    local issues_dir="${ISSUES_DIR:-issues}"
    local path="${issues_dir}/${id}.md"
    local working_path="${path}.working"

    if [[ -f "$working_path" ]]; then
        die "$EXIT_GENERAL_ERROR" "Issue $id is already locked (found $working_path)"
    fi

    mv "$path" "$working_path"
    log_debug "Locked issue $id"
}

# Unlock issue
issue_unlock() {
    local id="$1"
    local issues_dir="${ISSUES_DIR:-issues}"
    local path="${issues_dir}/${id}.md"
    local working_path="${path}.working"

    if [[ -f "$working_path" ]]; then
        mv "$working_path" "$path"
        log_debug "Unlocked issue $id"
    fi
}

# Check if issue is locked
issue_is_locked() {
    local id="$1"
    local issues_dir="${ISSUES_DIR:-issues}"
    local path="${issues_dir}/${id}.md"
    [[ -f "${path}.working" ]]
}

# ==================== Completion Check ====================

# Check if issue is complete
issue_is_complete() {
    local id="$1"
    local state
    state=$(issue_get_state "$id")

    if [[ "$state" == "COMPLETED" ]]; then
        return 0
    fi

    # For SPLIT issues, check if all children are complete
    if [[ "$state" == "SPLIT" ]]; then
        local path
        path=$(get_issue_path "$id")
        issue_parse_frontmatter "$path"

        if [[ -z "$ISSUE_CHILDREN" ]]; then
            return 1
        fi

        IFS=',' read -ra children <<< "$ISSUE_CHILDREN"
        for child in "${children[@]}"; do
            if ! issue_is_complete "$child"; then
                return 1
            fi
        done
        return 0
    fi

    return 1
}

# ==================== Mark Stuck ====================

# Mark issue as stuck with reason
issue_mark_stuck() {
    local id="$1"
    local reason="$2"
    local path
    path=$(get_issue_path "$id")

    # Handle locked files
    if [[ -f "${path}.working" ]]; then
        path="${path}.working"
    fi

    # Update state
    issue_set_state "$id" "STUCK"

    # Append reason to progress notes
    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')

    echo "" >> "$path"
    echo "## Progress Notes" >> "$path"
    echo "" >> "$path"
    echo "**[$timestamp] STUCK:** $reason" >> "$path"

    log_warn "Issue $id marked STUCK: $reason"
}

# ==================== Load Issue ====================

# Load issue data into globals
issue_load() {
    local id="$1"
    local path
    path=$(get_issue_path "$id")

    # Handle locked files
    if [[ -f "${path}.working" ]]; then
        path="${path}.working"
    fi

    if [[ ! -f "$path" ]]; then
        die "$EXIT_ISSUE_NOT_FOUND" "Issue $id not found at $path"
    fi

    issue_parse_frontmatter "$path"
}
