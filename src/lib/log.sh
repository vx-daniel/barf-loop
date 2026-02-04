#!/bin/bash
# lib/log.sh - Logging framework (Tier 1 - no dependencies)
set -Eeuo pipefail

# Default log level and file
LOG_LEVEL="${LOG_LEVEL:-INFO}"
LOG_FILE="${LOG_FILE:-.logs/barf.log}"

# Log levels (associative array)
declare -gA LOG_LEVELS=(
    [DEBUG]=0
    [INFO]=1
    [WARN]=2
    [ERROR]=3
)

# log - Write log message
# Usage: log LEVEL "message"
log() {
    local level="$1"
    shift
    local message="$*"

    local current_level="${LOG_LEVELS[$LOG_LEVEL]:-1}"
    local target_level="${LOG_LEVELS[$level]:-1}"

    # Skip if below current log level
    (( target_level >= current_level )) || return 0

    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    local formatted="[$timestamp] [$level] $message"

    # Ensure log directory exists
    local log_dir
    log_dir=$(dirname "$LOG_FILE")
    [[ -d "$log_dir" ]] || mkdir -p "$log_dir"

    # Write to log file
    echo "$formatted" >> "$LOG_FILE"

    # ERROR also goes to stderr
    [[ "$level" == "ERROR" ]] && echo "$formatted" >&2

    return 0
}

# Convenience functions
log_debug() { log DEBUG "$@"; }
log_info()  { log INFO "$@"; }
log_warn()  { log WARN "$@"; }
log_error() { log ERROR "$@"; }
