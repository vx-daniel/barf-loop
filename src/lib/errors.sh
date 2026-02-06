#!/bin/bash
# lib/errors.sh - Exit codes and error handling (Tier 1 - no dependencies)
set -Eeuo pipefail

# Exit codes
readonly EXIT_SUCCESS=0
readonly EXIT_GENERAL_ERROR=1
readonly EXIT_INVALID_USAGE=2
readonly EXIT_ISSUE_NOT_FOUND=3
readonly EXIT_TESTS_FAILED=4
readonly EXIT_CONTEXT_OVERFLOW=5
readonly EXIT_MISSING_DEPENDENCY=6
readonly EXIT_LOCK_CONFLICT=7

# Valid modes for CLI
readonly VALID_MODES="plan build status init doctor"

# die - Exit with error code and message
# Usage: die [exit_code] "message"
die() {
    local code="${1:-$EXIT_GENERAL_ERROR}"
    local message="${2:-Unknown error}"

    # If first arg is not a number, treat it as message with default code
    if ! [[ "$code" =~ ^[0-9]+$ ]]; then
        message="$code"
        code="$EXIT_GENERAL_ERROR"
    fi

    echo "ERROR: $message" >&2
    exit "$code"
}

# Actionable error message helpers
error_issue_not_found() {
    local issue_id="$1"
    local issues_dir="${ISSUES_DIR:-issues}"

    cat >&2 <<EOF
Issue '$issue_id' not found

Searched for: $issues_dir/$issue_id.md
Directory contents:
$(ls -1 "$issues_dir"/*.md 2>/dev/null | head -5 || echo '  (none)')

To create a new issue:
  cp $issues_dir/TEMPLATE.md $issues_dir/$issue_id.md
EOF
}

error_invalid_mode() {
    local mode="$1"

    cat >&2 <<EOF
Invalid mode '$mode'

Valid modes: $VALID_MODES

Examples:
  barf plan              # Plan next issue
  barf build             # Build next issue
  barf status            # Show progress dashboard
  barf build --issue=001 # Build specific issue
EOF
}

error_missing_dependency() {
    local cmd="$1"

    cat >&2 <<EOF
Required command not found: $cmd

Install:
  macOS:  brew install $cmd
  Ubuntu: sudo apt install $cmd
  Debian: sudo apt-get install $cmd
EOF
}
