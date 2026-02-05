#!/bin/bash
# lib/dashboard.sh - Progress dashboard and status display (Tier 2)
set -Eeuo pipefail

# Progress bar characters
readonly PROGRESS_FILLED="█"
readonly PROGRESS_EMPTY="░"

# Render a progress bar
# Usage: render_progress_bar <percent> <width>
render_progress_bar() {
    local percent="$1"
    local width="${2:-10}"

    # Clamp to 0-100
    (( percent < 0 )) && percent=0
    (( percent > 100 )) && percent=100

    local filled=$(( width * percent / 100 ))
    local empty=$(( width - filled ))

    local bar=""
    for ((i = 0; i < filled; i++)); do
        bar+="$PROGRESS_FILLED"
    done
    for ((i = 0; i < empty; i++)); do
        bar+="$PROGRESS_EMPTY"
    done

    echo "$bar"
}

# Count issues by state
# Usage: count_issues_by_state "NEW"
count_issues_by_state() {
    local target_state="$1"
    local issues_dir="${ISSUES_DIR:-issues}"
    local count=0

    # Use nullglob to handle no matches
    local old_nullglob
    old_nullglob=$(shopt -p nullglob || true)
    shopt -s nullglob

    for file in "$issues_dir"/*.md; do
        [[ -f "$file" ]] || continue
        # Skip template
        [[ "$(basename "$file")" == "TEMPLATE.md" ]] && continue

        # Parse state from frontmatter
        local state=""
        while IFS= read -r line; do
            if [[ "$line" =~ ^state=(.*)$ ]]; then
                state="${BASH_REMATCH[1]}"
                break
            fi
        done < "$file"

        [[ "$state" == "$target_state" ]] && count=$((count + 1))
    done

    eval "$old_nullglob"
    echo "$count"
}

# Count total issues (excluding template)
count_total_issues() {
    local issues_dir="${ISSUES_DIR:-issues}"
    local count=0

    local old_nullglob
    old_nullglob=$(shopt -p nullglob || true)
    shopt -s nullglob

    for file in "$issues_dir"/*.md; do
        [[ -f "$file" ]] || continue
        [[ "$(basename "$file")" == "TEMPLATE.md" ]] && continue
        count=$((count + 1))
    done

    eval "$old_nullglob"
    echo "$count"
}

# Calculate overall progress percentage
calculate_progress() {
    local total
    total=$(count_total_issues)

    if [[ "$total" -eq 0 ]]; then
        echo "0"
        return
    fi

    local completed
    completed=$(count_issues_by_state "COMPLETED")

    echo $(( completed * 100 / total ))
}

# Generate PROGRESS.md file
generate_progress_md() {
    local progress_file="${PROGRESS_FILE:-PROGRESS.md}"
    local issues_dir="${ISSUES_DIR:-issues}"

    local total completed in_progress planned new stuck split
    total=$(count_total_issues)
    completed=$(count_issues_by_state "COMPLETED")
    in_progress=$(count_issues_by_state "IN_PROGRESS")
    planned=$(count_issues_by_state "PLANNED")
    new=$(count_issues_by_state "NEW")
    stuck=$(count_issues_by_state "STUCK")
    split=$(count_issues_by_state "SPLIT")

    local percent
    percent=$(calculate_progress)

    local bar
    bar=$(render_progress_bar "$percent" 20)

    cat > "$progress_file" <<EOF
# Progress Dashboard

## Overall Progress

$bar $percent%

**$completed / $total** issues completed

## Status Breakdown

| State | Count |
|-------|-------|
| NEW | $new |
| PLANNED | $planned |
| IN_PROGRESS | $in_progress |
| STUCK | $stuck |
| SPLIT | $split |
| COMPLETED | $completed |

## Issues

EOF

    # List all issues with their status
    local old_nullglob
    old_nullglob=$(shopt -p nullglob || true)
    shopt -s nullglob

    # Collect issues into array for sorting
    declare -a issues=()

    for file in "$issues_dir"/*.md; do
        [[ -f "$file" ]] || continue
        [[ "$(basename "$file")" == "TEMPLATE.md" ]] && continue

        local id="" title="" state=""
        while IFS= read -r line; do
            [[ "$line" == "---" ]] && continue
            if [[ "$line" =~ ^id=(.*)$ ]]; then
                id="${BASH_REMATCH[1]}"
            elif [[ "$line" =~ ^title=(.*)$ ]]; then
                title="${BASH_REMATCH[1]}"
            elif [[ "$line" =~ ^state=(.*)$ ]]; then
                state="${BASH_REMATCH[1]}"
            fi
            # Stop after frontmatter
            [[ -n "$id" && -n "$title" && -n "$state" ]] && break
        done < "$file"

        # Skip issues with missing fields
        [[ -z "$id" || -z "$title" || -z "$state" ]] && continue

        # Store as "sortkey|id|state|title"
        # Sort key handles split issues: 001 -> "001.0", 001-1 -> "001.1"
        local sort_key
        if [[ "$id" =~ ^([0-9]+)-([0-9]+)$ ]]; then
            # Split child: 001-1 -> sort as 001.1
            sort_key="${BASH_REMATCH[1]}.${BASH_REMATCH[2]}"
        else
            # Regular issue: 001 -> sort as 001.0
            sort_key="${id}.0"
        fi

        issues+=("${sort_key}|${id}|${state}|${title}")
    done

    # Sort numerically by sort key, then output
    printf '%s\n' "${issues[@]}" | sort -t'|' -k1,1V | while IFS='|' read -r sort_key id state title; do
        echo "- **$id** [$state] $title" >> "$progress_file"
    done

    eval "$old_nullglob"
}

# Show status in markdown format
show_status_markdown() {
    generate_progress_md
    cat "${PROGRESS_FILE:-PROGRESS.md}"
}

# Show status in plain text format
show_status_text() {
    local total completed percent bar
    total=$(count_total_issues)
    completed=$(count_issues_by_state "COMPLETED")
    percent=$(calculate_progress)
    bar=$(render_progress_bar "$percent" 20)

    echo "Progress: $bar $percent%"
    echo "Completed: $completed / $total"
    echo ""
    echo "NEW:         $(count_issues_by_state "NEW")"
    echo "PLANNED:     $(count_issues_by_state "PLANNED")"
    echo "IN_PROGRESS: $(count_issues_by_state "IN_PROGRESS")"
    echo "STUCK:       $(count_issues_by_state "STUCK")"
    echo "COMPLETED:   $completed"
}

# Show status in JSON format
show_status_json() {
    local total completed in_progress planned new stuck split percent

    total=$(count_total_issues)
    completed=$(count_issues_by_state "COMPLETED")
    in_progress=$(count_issues_by_state "IN_PROGRESS")
    planned=$(count_issues_by_state "PLANNED")
    new=$(count_issues_by_state "NEW")
    stuck=$(count_issues_by_state "STUCK")
    split=$(count_issues_by_state "SPLIT")
    percent=$(calculate_progress)

    cat <<EOF
{
  "total_issues": $total,
  "progress_percent": $percent,
  "counts": {
    "NEW": $new,
    "PLANNED": $planned,
    "IN_PROGRESS": $in_progress,
    "STUCK": $stuck,
    "SPLIT": $split,
    "COMPLETED": $completed
  }
}
EOF
}
