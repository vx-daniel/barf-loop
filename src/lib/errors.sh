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
readonly EXIT_RATE_LIMITED=8

# Global exit reason — set before exit to provide human-readable context
EXIT_REASON=""
_EXIT_STACK=""
_EXIT_SIGNAL=""

_on_err() {
    local i stack=""
    for ((i=1; i<${#FUNCNAME[@]}; i++)); do
        [[ -n "${stack}" ]] && stack+=" > "
        stack+="${FUNCNAME[${i}]}():${BASH_SOURCE[${i}]##*/}:${BASH_LINENO[$((i-1))]}"
    done
    _EXIT_STACK="${stack}"
}
trap _on_err ERR

# Signal traps — record which signal killed us before EXIT fires
_on_signal() {
    local sig="$1"
    _EXIT_SIGNAL="${sig}"
    EXIT_REASON="Killed by SIG${sig}"
    exit $((128 + $(kill -l "${sig}" 2>/dev/null || echo 15)))
}
trap '_on_signal TERM' TERM
trap '_on_signal INT' INT
trap '_on_signal HUP' HUP

# Exit trap handler — logs why the script exited
on_exit() {
    local exit_code=$?
    local reason="${EXIT_REASON}"

    # Default reason from exit code if not explicitly set
    if [[ -z "${reason}" ]]; then
        case ${exit_code} in
            0) return ;; # Silent on clean success
            1) reason="General error" ;;
            2) reason="Invalid usage" ;;
            3) reason="Issue not found" ;;
            4) reason="Tests failed" ;;
            5) reason="Context overflow" ;;
            6) reason="Missing dependency" ;;
            7) reason="Lock conflict" ;;
            8) reason="Rate limited" ;;
            *) reason="Unknown error (code: ${exit_code})" ;;
        esac
    fi

    # Build stack trace — use ERR snapshot if available, else live stack
    local stack="${_EXIT_STACK}"
    if [[ -z "${stack}" ]]; then
        local i
        for ((i=1; i<${#FUNCNAME[@]}; i++)); do
            [[ -n "${stack}" ]] && stack+=" > "
            stack+="${FUNCNAME[${i}]}():${BASH_SOURCE[${i}]##*/}:${BASH_LINENO[$((i-1))]}"
        done
    fi

    # Log if log_info is available (errors.sh loads before log.sh)
    if type -t log_info &>/dev/null; then
        log_info "Exit: code=${exit_code} reason=\"${reason}\" signal=${_EXIT_SIGNAL:-none}"
    fi

    # Write machine-readable exit reason for CI/automation
    local log_dir
    log_dir="$(dirname "${LOG_FILE:-.logs/barf.log}")"
    mkdir -p "${log_dir}" 2>/dev/null || true
    cat > "${log_dir}/exit_reason.log" <<EOF
timestamp="$(date -Iseconds 2>/dev/null || date '+%Y-%m-%dT%H:%M:%S')"
exit_code=${exit_code}
reason="${reason}"
signal="${_EXIT_SIGNAL:-none}"
stack_trace="${stack}"
issue_id="${ISSUE_ID:-none}"
mode="${MODE:-none}"
iteration=${BARF_ITERATION:-0}
EOF
}
trap on_exit EXIT

# Valid modes for CLI
readonly VALID_MODES="plan build status init doctor"

# die - Exit with error code and message
# Usage: die [exit_code] "message"
die() {
    local code="${1:-${EXIT_GENERAL_ERROR}}"
    local message="${2:-Unknown error}"

    # If first arg is not a number, treat it as message with default code
    if ! [[ "${code}" =~ ^[0-9]+$ ]]; then
        message="${code}"
        code="${EXIT_GENERAL_ERROR}"
    fi

    EXIT_REASON="${message}"
    echo "ERROR: ${message}" >&2
    exit "${code}"
}

# Actionable error message helpers
error_issue_not_found() {
    local issue_id="$1"
    local issues_dir="${ISSUES_DIR:-issues}"

    cat >&2 <<EOF
Issue '${issue_id}' not found

Searched for: ${issues_dir}/${issue_id}.md
Directory contents:
$(find "${issues_dir}" -maxdepth 1 -name "*.md" 2>/dev/null | head -5 || echo '  (none)')

To create a new issue:
  cp ${issues_dir}/TEMPLATE.md ${issues_dir}/${issue_id}.md
EOF
}

error_invalid_mode() {
    local mode="$1"

    cat >&2 <<EOF
Invalid mode '${mode}'

Valid modes: ${VALID_MODES}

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
Required command not found: ${cmd}

Install:
  macOS:  brew install ${cmd}
  Ubuntu: sudo apt install ${cmd}
  Debian: sudo apt-get install ${cmd}
EOF
}
