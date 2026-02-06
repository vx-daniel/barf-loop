#!/bin/bash
# lib/core.sh - Core utilities and dependency checks (Tier 1 - no dependencies except errors.sh)
set -Eeuo pipefail

# Check bash version (requires 4.0+ for associative arrays)
check_bash_version() {
    if ((BASH_VERSINFO[0] < 4)); then
        echo "Error: barf requires bash 4.0+" >&2
        echo "Current: $BASH_VERSION" >&2
        echo "Install: brew install bash (macOS)" >&2
        exit "${EXIT_MISSING_DEPENDENCY:-6}"
    fi
}

# Check for required command
# Usage: require_command "jq"
require_command() {
    local cmd="$1"

    if ! command -v "$cmd" &>/dev/null; then
        error_missing_dependency "$cmd"
        exit "${EXIT_MISSING_DEPENDENCY:-6}"
    fi
}

# Check all required dependencies
check_dependencies() {
    check_bash_version
    require_command jq
}

# Substitute prompt variables using sed (no envsubst dependency)
# Usage: substitute_prompt_vars "$prompt_file"
# Supported variables: $BARF_ISSUE_ID, $BARF_MODE, $BARF_ITERATION, $ISSUES_DIR, $PLAN_DIR
substitute_prompt_vars() {
    local file="$1"

    sed -e "s|\\\$BARF_ISSUE_ID|${BARF_ISSUE_ID:-}|g" \
        -e "s|\\\${BARF_ISSUE_ID}|${BARF_ISSUE_ID:-}|g" \
        -e "s|\\\$BARF_MODE|${BARF_MODE:-}|g" \
        -e "s|\\\${BARF_MODE}|${BARF_MODE:-}|g" \
        -e "s|\\\$BARF_ITERATION|${BARF_ITERATION:-}|g" \
        -e "s|\\\${BARF_ITERATION}|${BARF_ITERATION:-}|g" \
        -e "s|\\\$ISSUES_DIR|${ISSUES_DIR:-issues}|g" \
        -e "s|\\\${ISSUES_DIR}|${ISSUES_DIR:-issues}|g" \
        -e "s|\\\$PLAN_DIR|${PLAN_DIR:-plans}|g" \
        -e "s|\\\${PLAN_DIR}|${PLAN_DIR:-plans}|g" \
        "$file"
}

# Validate issue ID format (security: prevent injection)
# Valid: 001, 001-1, 123-45
# Invalid: empty, spaces, special chars, path traversal
validate_issue_id() {
    local id="$1"

    # Must not be empty
    [[ -z "$id" ]] && {
        echo "Issue ID cannot be empty" >&2
        return 1
    }

    # Check max length (prevent DoS via extremely long IDs)
    if [[ ${#id} -gt 50 ]]; then
        echo "Issue ID too long (max 50 characters): ${#id} chars" >&2
        return 1
    fi

    # Must match pattern: digits, optionally followed by -digits
    # This prevents injection attacks and path traversal
    if [[ ! "$id" =~ ^[0-9]+(-[0-9]+)?$ ]]; then
        echo "Invalid issue ID format: $id" >&2
        echo "Valid formats: 001, 001-1, 123-45" >&2
        return 1
    fi

    return 0
}

# Validate command variable for security (whitelist + metacharacter rejection)
# Usage: validate_test_command "$TEST_COMMAND" || die ...
# Returns: 0 if safe, 1 if unsafe
validate_test_command() {
    local cmd="$1"
    local var_name="${2:-TEST_COMMAND}"  # For error messages

    # Empty command is valid (feature disabled)
    [[ -z "$cmd" ]] && return 0

    # LAYER 1: Reject shell metacharacters that enable injection
    # Covers: chaining (;&&||), subshells ($`), pipes (|), braces ({})
    if [[ "$cmd" =~ [\;\&\|\`\$\(\)\{\}\<\>] ]]; then
        echo "$var_name contains unsafe shell metacharacters: $cmd" >&2
        return 1
    fi

    # Extract first word (the actual command)
    local cmd_name
    cmd_name="${cmd%% *}"

    # LAYER 2: Whitelist check for command name
    case "$cmd_name" in
        # Test runners
        bats|npm|npx|pytest|make|cargo|go|yarn|pnpm|mvn|gradle|jest|mocha|vitest)
            return 0
            ;;
        *)
            echo "$var_name uses non-whitelisted command: $cmd_name" >&2
            echo "Allowed: bats, npm, npx, pytest, make, cargo, go, yarn, pnpm, mvn, gradle, jest, mocha, vitest" >&2
            return 1
            ;;
    esac
}

# Get full path to issue file
# Usage: get_issue_path "001" -> "/path/to/issues/001.md"
# Automatically returns .working path if file is locked
get_issue_path() {
    local id="$1"
    local issues_dir="${ISSUES_DIR:-issues}"
    local path="${issues_dir}/${id}.md"

    # Handle locked files (.working suffix)
    if [[ ! -f "$path" ]] && [[ -f "${path}.working" ]]; then
        echo "${path}.working"
    else
        echo "$path"
    fi
}

# Determine script directory (handles symlinks)
get_script_dir() {
    local source="${BASH_SOURCE[0]}"
    while [[ -L "$source" ]]; do
        local dir
        dir=$(cd -P "$(dirname "$source")" && pwd)
        source=$(readlink "$source")
        [[ "$source" != /* ]] && source="$dir/$source"
    done
    cd -P "$(dirname "$source")" && pwd
}
