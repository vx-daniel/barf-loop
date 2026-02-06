#!/bin/bash
# lib/config.sh - Configuration loading and validation (Tier 1)
set -Eeuo pipefail

# Model context limits lookup table
declare -gA MODEL_CONTEXT_LIMITS=(
    ["opus"]=200000
    ["sonnet"]=200000
    ["haiku"]=200000
    ["sonnet-1m"]=1000000
)

# Default configuration values
set_defaults() {
    # Context management
    CONTEXT_USAGE_PERCENT="${CONTEXT_USAGE_PERCENT:-75}"
    MAX_AUTO_SPLITS="${MAX_AUTO_SPLITS:-3}"

    # Paths
    ISSUES_DIR="${ISSUES_DIR:-issues}"
    PROGRESS_FILE="${PROGRESS_FILE:-PROGRESS.md}"
    AGENTS_FILE="${AGENTS_FILE:-AGENTS.md}"
    PLAN_DIR="${PLAN_DIR:-plans}"
    LOG_FILE="${LOG_FILE:-.logs/barf.log}"

    # Modes
    DEFAULT_MODE="${DEFAULT_MODE:-plan}"
    MAX_ITERATIONS="${MAX_ITERATIONS:-0}"
    CLAUDE_TIMEOUT="${CLAUDE_TIMEOUT:-3600}"  # 1 hour default

    # Validation commands
    TEST_COMMAND="${TEST_COMMAND:-}"
    LINT_COMMAND="${LINT_COMMAND:-}"
    TYPE_CHECK_COMMAND="${TYPE_CHECK_COMMAND:-}"

    # Models
    PLAN_MODEL="${PLAN_MODEL:-opus}"
    BUILD_MODEL="${BUILD_MODEL:-sonnet}"
    SPLIT_MODEL="${SPLIT_MODEL:-sonnet}"
    EXTENDED_CONTEXT_MODEL="${EXTENDED_CONTEXT_MODEL:-opus}"

    # Git
    PUSH_STRATEGY="${PUSH_STRATEGY:-iteration}"

    # Plugins
    PLUGIN_DIR="${PLUGIN_DIR:-plugins}"
}

# Validate configuration values (fail fast)
validate_config() {
    # CONTEXT_USAGE_PERCENT must be numeric and 1-100
    if [[ ! "$CONTEXT_USAGE_PERCENT" =~ ^[0-9]+$ ]]; then
        die "$EXIT_GENERAL_ERROR" "CONTEXT_USAGE_PERCENT must be numeric (got: $CONTEXT_USAGE_PERCENT)"
    fi
    if (( CONTEXT_USAGE_PERCENT < 1 || CONTEXT_USAGE_PERCENT > 100 )); then
        die "$EXIT_GENERAL_ERROR" "CONTEXT_USAGE_PERCENT must be 1-100 (got: $CONTEXT_USAGE_PERCENT)"
    fi

    # MAX_AUTO_SPLITS must be numeric
    if [[ ! "$MAX_AUTO_SPLITS" =~ ^[0-9]+$ ]]; then
        die "$EXIT_GENERAL_ERROR" "MAX_AUTO_SPLITS must be numeric (got: $MAX_AUTO_SPLITS)"
    fi

    # MAX_ITERATIONS must be numeric
    if [[ ! "$MAX_ITERATIONS" =~ ^[0-9]+$ ]]; then
        die "$EXIT_GENERAL_ERROR" "MAX_ITERATIONS must be numeric (got: $MAX_ITERATIONS)"
    fi

    # CLAUDE_TIMEOUT must be numeric
    if [[ ! "$CLAUDE_TIMEOUT" =~ ^[0-9]+$ ]]; then
        die "$EXIT_GENERAL_ERROR" "CLAUDE_TIMEOUT must be numeric (got: $CLAUDE_TIMEOUT)"
    fi

    # PUSH_STRATEGY must be valid
    case "$PUSH_STRATEGY" in
        iteration|on_complete|manual) ;;
        *) die "$EXIT_GENERAL_ERROR" "PUSH_STRATEGY must be iteration|on_complete|manual (got: $PUSH_STRATEGY)" ;;
    esac

    # Command security validation
    if [[ -n "${TEST_COMMAND:-}" ]]; then
        validate_test_command "$TEST_COMMAND" "TEST_COMMAND" || \
            die "$EXIT_INVALID_USAGE" "Security: Unsafe TEST_COMMAND rejected"
    fi

    # Directory paths should not have trailing slashes
    if [[ "$ISSUES_DIR" == */ ]]; then
        die "$EXIT_GENERAL_ERROR" "ISSUES_DIR should not have trailing slash (got: $ISSUES_DIR)
Fix: Remove trailing slash in .barfrc"
    fi

    if [[ "$PLAN_DIR" == */ ]]; then
        die "$EXIT_GENERAL_ERROR" "PLAN_DIR should not have trailing slash (got: $PLAN_DIR)
Fix: Remove trailing slash in .barfrc"
    fi

    log_debug "Config validation passed"
}

# Load configuration
# Set BARF_SKIP_CONFIG_CHECK=1 to skip .barfrc requirement (for init command)
load_config() {
    # Set defaults first
    set_defaults

    # FAIL FAST: .barfrc must exist (unless skipped for init)
    if [[ "${BARF_SKIP_CONFIG_CHECK:-0}" != "1" && ! -f ".barfrc" ]]; then
        die "$EXIT_INVALID_USAGE" "Configuration not found: .barfrc

Barf requires a .barfrc file in the current directory.

Initialize a new project:
  barf init

Or copy from installation:
  cp ~/.local/share/barf/.barfrc.example .barfrc"
    fi

    # Source .barfrc if present
    if [[ -f ".barfrc" ]]; then
        # shellcheck source=/dev/null
        source ".barfrc"
        log_debug "Loaded .barfrc"
    fi

    # Source user config if present
    if [[ -f "${HOME}/.config/barf/config" ]]; then
        # shellcheck source=/dev/null
        source "${HOME}/.config/barf/config"
        log_debug "Loaded user config"
    fi

    # Validate configuration (fail fast)
    validate_config
}

# Get model for mode
# Usage: get_model_for_mode "plan" -> "opus"
get_model_for_mode() {
    local mode="$1"
    local extended="${2:-false}"

    if [[ "$extended" == "true" ]]; then
        echo "${EXTENDED_CONTEXT_MODEL:-opus}"
        return
    fi

    case "$mode" in
        plan) echo "${PLAN_MODEL:-opus}" ;;
        build) echo "${BUILD_MODEL:-sonnet}" ;;
        split) echo "${SPLIT_MODEL:-sonnet}" ;;
        *) echo "${BUILD_MODEL:-sonnet}" ;;
    esac
}

# Get raw context limit for model
# Usage: get_model_context_limit "sonnet" -> 200000
get_model_context_limit() {
    local model="$1"
    echo "${MODEL_CONTEXT_LIMITS[$model]:-200000}"
}

# Get context threshold for model (limit * percentage)
# Usage: get_context_threshold "sonnet" -> 150000
get_context_threshold() {
    local model="$1"
    local limit percent
    limit=$(get_model_context_limit "$model")
    percent="${CONTEXT_USAGE_PERCENT}"

    echo $(( limit * percent / 100 ))
}

# Initialize defaults when config.sh is sourced
# This ensures defaults are always available, even in tests
set_defaults
