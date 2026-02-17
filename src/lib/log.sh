#!/bin/bash
# lib/log.sh - Logging framework (Tier 1 - no dependencies)
set -Eeuo pipefail

# Default log level and file
LOG_LEVEL="${LOG_LEVEL:-INFO}"
LOG_FILE="${LOG_FILE:-.logs/barf.log}"

# Rotate log file if too large
#
# Rotates log file when it exceeds MAX_LOG_SIZE.
# Keeps MAX_LOG_FILES rotated copies (e.g., barf.log.1, barf.log.2).
#
# Arguments:
#   $1 - Log file path (optional, default: $LOG_FILE)
#
# Returns:
#   0 (success)
#
# Side effects:
#   - Renames log files (barf.log -> barf.log.1, etc.)
#   - Deletes oldest log file if limit exceeded
#   - Creates new empty log file
#
rotate_log_if_needed() {
    local log_file="${1:-${LOG_FILE}}"
    local max_size="${MAX_LOG_SIZE:-10485760}"
    local max_files="${MAX_LOG_FILES:-10}"

    [[ -f "${log_file}" ]] || return 0

    local file_size
    file_size=$(stat -c%s "${log_file}" 2>/dev/null || stat -f%z "${log_file}" 2>/dev/null || echo 0)

    [[ ${file_size} -lt ${max_size} ]] && return 0

    # Rotate: remove oldest, shift others
    local oldest="${log_file}.${max_files}"
    [[ -f "${oldest}" ]] && rm "${oldest}"

    for ((i=max_files-1; i>=1; i--)); do
        local current="${log_file}.${i}"
        local next="${log_file}.$((i+1))"
        [[ -f "${current}" ]] && mv "${current}" "${next}"
    done

    mv "${log_file}" "${log_file}.1"
    touch "${log_file}"
}

# Log levels (associative array)
declare -gA LOG_LEVELS=(
    [DEBUG]=0
    [INFO]=1
    [WARN]=2
    [ERROR]=3
)

# Write log message
#
# Logs message with timestamp and level filtering.
# ERROR level messages also output to stderr.
#
# Arguments:
#   $1 - Log level (DEBUG, INFO, WARN, ERROR)
#   $* - Message to log
#
# Returns:
#   0 (success)
#
# Side effects:
#   - Appends to LOG_FILE
#   - Creates log directory if needed
#   - Writes to stderr for ERROR level
#
# Examples:
#   log INFO "Starting build"
#   log ERROR "Build failed"
#
log() {
    local level="$1"
    shift
    local message="$*"

    local current_level="${LOG_LEVELS[${LOG_LEVEL}]:-1}"
    local target_level="${LOG_LEVELS[${level}]:-1}"

    # Skip if below current log level
    (( target_level >= current_level )) || return 0

    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    local formatted="[${timestamp}] [${level}] ${message}"

    # Ensure log directory exists
    local log_dir
    log_dir=$(dirname "${LOG_FILE}")
    [[ -d "${log_dir}" ]] || mkdir -p "${log_dir}"

    # Write to log file
    echo "${formatted}" >> "${LOG_FILE}"

    case "${level}" in
        "INFO")
            echo -e "${BLUE:-}INFO:${RESET:-} ${message}" >&2
            ;;
        "WARNING")
            echo -e "${YELLOW:-}WARNING:${RESET:-} ${message}" >&2
            ;;
        "ERROR")
            echo -e "${RED:-}ERROR:${RESET:-} ${formatted}" >&2
            ;;
    esac

    # ERROR also goes to stderr
    # [[ "${level}" == "ERROR" ]] && echo "${formatted}" >&2

    return 0
}

# Convenience functions
log_debug() { log DEBUG "$@"; }
log_info()  { log INFO "$@"; }
log_warn()  { log WARN "$@"; }
log_error() { log ERROR "$@"; }
