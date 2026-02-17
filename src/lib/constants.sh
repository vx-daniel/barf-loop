#!/bin/bash
# lib/constants.sh - Global constants for barf (Tier 1)
# Constants should be readonly and SCREAMING_SNAKE_CASE

# Source guard - prevent re-declaration errors
[[ -n "${_BARF_CONSTANTS_LOADED:-}" ]] && return 0
_BARF_CONSTANTS_LOADED=1

# === Context Management ===
readonly DEFAULT_CONTEXT_USAGE_PERCENT=75
readonly CONTEXT_WARNING_THRESHOLD_PCT=50
readonly CONTEXT_DANGER_THRESHOLD_PCT=75
readonly CONTEXT_CAUTION_START_PCT=40
readonly CONTEXT_CAUTION_END_PCT=60

# === Model Limits ===
readonly STANDARD_MODEL_CONTEXT_LIMIT=200000
readonly EXTENDED_MODEL_CONTEXT_LIMIT=1000000
readonly CLAUDE_AUTOCOMPACT_DISABLED_PCT=100

# === Auto-Split Configuration ===
readonly DEFAULT_MAX_AUTO_SPLITS=3

# === Display Configuration ===
readonly CONTEXT_BAR_WIDTH=20
readonly DASHBOARD_BAR_WIDTH=20
readonly DEFAULT_PROGRESS_BAR_WIDTH=10
readonly SPINNER_REFRESH_INTERVAL_SEC=0.1
readonly SPINNER_FRAME_COUNT=10

# === System Requirements ===
readonly MIN_BASH_MAJOR_VERSION=4

# === Error Display ===
readonly ERROR_FILE_LISTING_LIMIT=5

# === Math Constants ===
readonly PERCENT_DIVISOR=100
readonly PERCENT_MULTIPLIER=100
readonly MAX_PERCENT_VALUE=100

# === Time Constants ===
readonly NS_TO_DECISECONDS_DIVISOR=100000000

# === File Size Limits ===
readonly MAX_LOG_FILE_SIZE_BYTES=52428800     # 50MB

# === Timeout Configuration ===
readonly DEFAULT_CLAUDE_TIMEOUT_SECONDS=3600  # 1 hour

# === Documentation ===
readonly AGENTS_FILE_MAX_LINES=60

# === Terminal Colors ===
# Disabled when stdout is not a terminal (CI, pipes, tests)
if [[ -t 1 ]]; then
    readonly RED=$'\033[0;31m'
    readonly GREEN=$'\033[0;32m'
    readonly YELLOW=$'\033[0;33m'
    readonly BLUE=$'\033[0;34m'
    readonly BOLD=$'\033[1m'
    readonly RESET=$'\033[0m'
else
    readonly RED=''
    readonly GREEN=''
    readonly YELLOW=''
    readonly BLUE=''
    readonly BOLD=''
    readonly RESET=''
fi
