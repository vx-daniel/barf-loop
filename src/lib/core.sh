#!/bin/bash
# lib/core.sh - Core utilities and dependency checks (Tier 1 - no dependencies except errors.sh)
set -Eeuo pipefail

# Check if bash version meets minimum requirements
#
# Barf requires bash 4.0+ for associative arrays and other modern features.
# Exits with error if version is too old.
#
# Arguments:
#   None
#
# Returns:
#   0 if bash version is 4.0 or higher
#   Exits with EXIT_MISSING_DEPENDENCY if bash version is too old
#
# Side effects:
#   - Writes error messages to stderr if version check fails
#   - Exits the process on version mismatch
#
# Examples:
#   check_bash_version  # Called during initialization
#
check_bash_version() {
    if ((BASH_VERSINFO[0] < MIN_BASH_MAJOR_VERSION)); then
        echo "Error: barf requires bash 4.0+" >&2
        echo "Current: $BASH_VERSION" >&2
        echo "Install: brew install bash (macOS)" >&2
        exit "${EXIT_MISSING_DEPENDENCY:-6}"
    fi
}

# Check if a required external command is available
#
# Verifies that a command exists in PATH. If missing, displays
# a helpful error message with installation instructions and exits.
#
# Arguments:
#   $1 - Command name to check (e.g., "jq", "claude")
#
# Returns:
#   0 if command is found in PATH
#   Exits with EXIT_MISSING_DEPENDENCY if command is not found
#
# Side effects:
#   - Calls error_missing_dependency() which displays installation help
#   - Exits the process if command is missing
#
# Examples:
#   require_command "jq"
#   require_command "claude"
#
require_command() {
    local cmd="$1"

    if ! command -v "$cmd" &>/dev/null; then
        error_missing_dependency "$cmd"
        exit "${EXIT_MISSING_DEPENDENCY:-6}"
    fi
}

# Verify all required dependencies are installed
#
# Runs all dependency checks (bash version, required commands).
# Called during barf initialization before any other operations.
#
# Arguments:
#   None
#
# Returns:
#   0 if all dependencies are satisfied
#   Exits via child functions if any dependency is missing
#
# Side effects:
#   - May exit the process if dependencies are missing
#
# Examples:
#   check_dependencies  # Called during startup
#
check_dependencies() {
    check_bash_version
    require_command jq
}

# Substitute barf-specific variables in prompt files
#
# Replaces template variables in prompt files with their current values.
# Uses sed instead of envsubst to avoid external dependencies. Handles
# both $VAR and ${VAR} syntax for all supported variables.
#
# Arguments:
#   $1 - Path to prompt file to process
#
# Returns:
#   0 on success (outputs transformed content to stdout)
#   Non-zero on sed failure
#
# Side effects:
#   - Reads from specified file
#   - Outputs transformed content to stdout (caller must capture/redirect)
#   - Does not modify the original file
#
# Supported variables:
#   $BARF_ISSUE_ID - Current issue being worked on (e.g., "001", "005-2")
#   $BARF_MODE - Current execution mode (plan, build, split)
#   $BARF_ITERATION - Current iteration number (0, 1, 2, ...)
#   $ISSUES_DIR - Issues directory path (default: "issues")
#   $PLAN_DIR - Plans directory path (default: "plans")
#
# Security notes:
#   - Uses sed with literal replacement (no eval or command substitution)
#   - Variables are expanded but not interpreted as code
#   - Safe for use with untrusted prompt content
#
# Examples:
#   substitute_prompt_vars "src/prompts/PROMPT_build.md" > /tmp/prompt.txt
#   cat prompt.template | substitute_prompt_vars /dev/stdin
#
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

# Validate issue ID format to prevent path traversal attacks
#
# SECURITY: This is the primary defense against directory traversal.
# Issue IDs are used in file paths throughout the codebase, so strict
# validation is critical to prevent reading/writing arbitrary files.
#
# Valid formats: numeric IDs with optional split suffix (001, 001-1, 123-45)
# Invalid: empty strings, spaces, special characters, path traversal attempts
#
# Arguments:
#   $1 - Issue ID to validate
#
# Returns:
#   0 if valid format (safe to use in file operations)
#   1 on validation failure (writes error to stderr)
#
# Side effects:
#   - Writes error messages to stderr on validation failure
#   - Does NOT call die() - caller must handle validation failure
#
# Attack vectors prevented:
#   - Path traversal: "../../../etc/passwd", "../../.ssh/id_rsa"
#   - Null bytes: "001\x00.md" (could bypass extension checks)
#   - Shell metacharacters: "001; rm -rf /", "001 && cat /etc/passwd"
#   - Absolute paths: "/etc/issue", "/tmp/malicious"
#   - Relative paths: "./local", "../parent"
#   - Length-based DoS: 10000-character strings
#
# Examples:
#   validate_issue_id "001"              # Valid: basic issue
#   validate_issue_id "005-2"            # Valid: split issue
#   validate_issue_id "123-45"           # Valid: multi-digit split
#   validate_issue_id "../etc/passwd"    # Invalid: path traversal
#   validate_issue_id "001; rm -rf /"    # Invalid: shell injection
#   validate_issue_id ""                 # Invalid: empty string
#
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

# Get full filesystem path to an issue file
#
# Resolves issue ID to full path, automatically handling locked files.
# If an issue is locked (has .working suffix), returns that path instead.
#
# Arguments:
#   $1 - Issue ID (e.g., "001", "005-2")
#
# Returns:
#   0 on success (outputs path to stdout)
#   Path ends with .working if issue is currently locked
#
# Side effects:
#   - Outputs path string to stdout
#   - Checks filesystem for .working suffix
#
# Examples:
#   path=$(get_issue_path "001")
#   # Returns "issues/001.md" or "issues/001.md.working" if locked
#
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

# Determine the real directory containing the script
#
# Resolves symlinks to find the actual script directory, not where
# it was invoked from. Essential for finding lib/ directory when
# barf is symlinked into PATH.
#
# Arguments:
#   None (uses BASH_SOURCE[0])
#
# Returns:
#   0 on success (outputs directory path to stdout)
#
# Side effects:
#   - Outputs absolute directory path to stdout
#   - Follows symlink chain to find real location
#
# Examples:
#   SCRIPT_DIR=$(get_script_dir)
#   source "${SCRIPT_DIR}/lib/errors.sh"
#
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
