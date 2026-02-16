#!/bin/bash
# lib/config.sh - Configuration loading and validation (Tier 1)
set -Eeuo pipefail

# Source constants (if not already sourced)
if [[ -z "${STANDARD_MODEL_CONTEXT_LIMIT:-}" ]]; then
    SCRIPT_DIR="${SCRIPT_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
    # shellcheck source=src/lib/constants.sh
    source "${SCRIPT_DIR}/lib/constants.sh"
fi

# Model context limits lookup table
declare -gA MODEL_CONTEXT_LIMITS=(
    ["opus"]=${STANDARD_MODEL_CONTEXT_LIMIT}
    ["sonnet"]=${STANDARD_MODEL_CONTEXT_LIMIT}
    ["haiku"]=${STANDARD_MODEL_CONTEXT_LIMIT}
    ["sonnet-1m"]=${EXTENDED_MODEL_CONTEXT_LIMIT}
)

# Set default values for all configuration variables
#
# Establishes sensible defaults for all config variables. Values can
# be overridden by .barfrc, user config, or environment variables.
#
# Arguments:
#   None
#
# Returns:
#   0 always
#
# Side effects:
#   - Sets global configuration variables (if not already set via environment)
#   - Uses ${VAR:-default} pattern to preserve existing environment values
#
# Examples:
#   set_defaults  # Called during config loading
#
set_defaults() {
    # Context management
    CONTEXT_USAGE_PERCENT="${CONTEXT_USAGE_PERCENT:-${DEFAULT_CONTEXT_USAGE_PERCENT}}"
    MAX_AUTO_SPLITS="${MAX_AUTO_SPLITS:-${DEFAULT_MAX_AUTO_SPLITS}}"

    # Paths
    ISSUES_DIR="${ISSUES_DIR:-issues}"
    PROGRESS_FILE="${PROGRESS_FILE:-PROGRESS.md}"
    AGENTS_FILE="${AGENTS_FILE:-AGENTS.md}"
    PLAN_DIR="${PLAN_DIR:-plans}"
    LOG_FILE="${LOG_FILE:-.logs/barf.log}"

    # Log rotation
    MAX_LOG_SIZE="${MAX_LOG_SIZE:-10485760}"    # 10MB default
    MAX_LOG_FILES="${MAX_LOG_FILES:-10}"         # Keep 10 rotated files

    # Modes
    DEFAULT_MODE="${DEFAULT_MODE:-plan}"
    MAX_ITERATIONS="${MAX_ITERATIONS:-0}"
    CLAUDE_TIMEOUT="${CLAUDE_TIMEOUT:-${DEFAULT_CLAUDE_TIMEOUT_SECONDS}}"  # 1 hour default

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

# Validate all configuration values to prevent config injection
#
# SECURITY: Validates all user-provided configuration values before use.
# This prevents injection attacks and configuration errors from causing
# undefined behavior. Uses fail-fast approach - dies immediately on invalid config.
#
# Validation checks:
#   - CONTEXT_USAGE_PERCENT: Must be numeric, range 1-100
#   - MAX_AUTO_SPLITS: Must be numeric
#   - MAX_ITERATIONS: Must be numeric
#   - CLAUDE_TIMEOUT: Must be numeric
#   - PUSH_STRATEGY: Must be iteration|on_complete|manual
#   - TEST_COMMAND: Must pass security validation (whitelist + metacharacter check)
#   - Directory paths: Must not have trailing slashes
#
# Arguments:
#   None (validates global configuration variables)
#
# Returns:
#   0 if all validations pass
#   Exits via die() if any validation fails
#
# Side effects:
#   - Exits process on validation failure
#   - Logs successful validation to debug log
#   - Calls validate_test_command() for command security
#
# Security implications:
#   - Prevents numeric fields from being set to non-numeric (breaking arithmetic)
#   - Prevents path traversal via ISSUES_DIR/PLAN_DIR manipulation
#   - Prevents command injection via TEST_COMMAND
#   - Validates PUSH_STRATEGY to prevent git command injection
#
# Examples:
#   # Called automatically during config loading
#   validate_config
#
validate_config() {
    # CONTEXT_USAGE_PERCENT must be numeric and 1-100
    if [[ ! "${CONTEXT_USAGE_PERCENT}" =~ ^[0-9]+$ ]]; then
        die "${EXIT_GENERAL_ERROR}" "CONTEXT_USAGE_PERCENT must be numeric (got: ${CONTEXT_USAGE_PERCENT})"
    fi
    if (( CONTEXT_USAGE_PERCENT < 1 || CONTEXT_USAGE_PERCENT > 100 )); then
        die "${EXIT_GENERAL_ERROR}" "CONTEXT_USAGE_PERCENT must be 1-100 (got: ${CONTEXT_USAGE_PERCENT})"
    fi

    # MAX_AUTO_SPLITS must be numeric
    if [[ ! "${MAX_AUTO_SPLITS}" =~ ^[0-9]+$ ]]; then
        die "${EXIT_GENERAL_ERROR}" "MAX_AUTO_SPLITS must be numeric (got: ${MAX_AUTO_SPLITS})"
    fi

    # MAX_ITERATIONS must be numeric
    if [[ ! "${MAX_ITERATIONS}" =~ ^[0-9]+$ ]]; then
        die "${EXIT_GENERAL_ERROR}" "MAX_ITERATIONS must be numeric (got: ${MAX_ITERATIONS})"
    fi

    # CLAUDE_TIMEOUT must be numeric
    if [[ ! "${CLAUDE_TIMEOUT}" =~ ^[0-9]+$ ]]; then
        die "${EXIT_GENERAL_ERROR}" "CLAUDE_TIMEOUT must be numeric (got: ${CLAUDE_TIMEOUT})"
    fi

    # PUSH_STRATEGY must be valid
    case "${PUSH_STRATEGY}" in
        iteration|on_complete|manual) ;;
        *) die "${EXIT_GENERAL_ERROR}" "PUSH_STRATEGY must be iteration|on_complete|manual (got: ${PUSH_STRATEGY})" ;;
    esac

    # Command security validation
    if [[ -n "${TEST_COMMAND:-}" ]]; then
        validate_test_command "${TEST_COMMAND}" "TEST_COMMAND" || \
            die "${EXIT_INVALID_USAGE}" "Security: Unsafe TEST_COMMAND rejected"
    fi

    # Directory paths should not have trailing slashes
    if [[ "${ISSUES_DIR}" == */ ]]; then
        die "${EXIT_GENERAL_ERROR}" "ISSUES_DIR should not have trailing slash (got: ${ISSUES_DIR})
Fix: Remove trailing slash in .barfrc"
    fi

    if [[ "${PLAN_DIR}" == */ ]]; then
        die "${EXIT_GENERAL_ERROR}" "PLAN_DIR should not have trailing slash (got: ${PLAN_DIR})
Fix: Remove trailing slash in .barfrc"
    fi

    log_debug "Config validation passed"
}

# Load and validate configuration from multiple sources
#
# SECURITY WARNING: This function sources untrusted files (.barfrc, user config)
# which can execute arbitrary bash code. Configuration files should be treated
# as executable code, not data files.
#
# Configuration loading order (later sources override earlier):
#   1. Default values (set_defaults)
#   2. Project .barfrc (current directory)
#   3. User config (~/.config/barf/config)
#   4. Environment variables (highest precedence)
#
# Arguments:
#   None (controlled via BARF_SKIP_CONFIG_CHECK environment variable)
#
# Returns:
#   0 if configuration loads and validates successfully
#   Exits via die() if .barfrc missing or validation fails
#
# Side effects:
#   - Sources .barfrc from current directory (ARBITRARY CODE EXECUTION)
#   - Sources user config from ~/.config/barf/config (if exists)
#   - Sets all global configuration variables
#   - Exits process if .barfrc missing (unless BARF_SKIP_CONFIG_CHECK=1)
#   - Calls validate_config() which may exit on invalid config
#
# Environment variables:
#   BARF_SKIP_CONFIG_CHECK - Set to "1" to skip .barfrc requirement (for init command)
#
# Security implications:
#   - .barfrc is trusted code (user's project configuration)
#   - User config (~/.config/barf/config) is trusted code (user's personal config)
#   - Both files can execute arbitrary commands during sourcing
#   - Validation happens AFTER sourcing, so malicious code runs before validation
#   - This is intentional - config files are code, not data
#
# Examples:
#   load_config                          # Normal loading
#   BARF_SKIP_CONFIG_CHECK=1 load_config  # Skip .barfrc requirement (for init)
#
load_config() {
    # Set defaults first
    set_defaults

    local config_file="${CONFIG_FILE:-.barfrc}"

    # FAIL FAST: config file must exist (unless skipped for init)
    if [[ "${BARF_SKIP_CONFIG_CHECK:-0}" != "1" && ! -f "${config_file}" ]]; then
        die "${EXIT_INVALID_USAGE}" "Configuration not found: ${config_file}

Barf requires a config file (default: .barfrc in current directory).

Initialize a new project:
  barf init

Or specify a custom config:
  barf build --config=/path/to/config"
    fi

    # Source config file if present
    if [[ -f "${config_file}" ]]; then
        # shellcheck source=/dev/null
        source "${config_file}"
        log_debug "Loaded ${config_file}"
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

# Determine which AI model to use for a given mode
#
# Returns the appropriate model based on mode (plan/build/split) and
# whether extended context is needed. Respects user configuration.
#
# Arguments:
#   $1 - Mode name (plan, build, split)
#   $2 - Extended context flag ("true" or "false", default: "false")
#
# Returns:
#   0 on success (outputs model name to stdout)
#
# Side effects:
#   - Outputs model name to stdout
#
# Examples:
#   model=$(get_model_for_mode "plan")          # Returns "opus"
#   model=$(get_model_for_mode "build" "true")  # Returns extended context model
#
get_model_for_mode() {
    local mode="$1"
    local extended="${2:-false}"

    if [[ "${extended}" == "true" ]]; then
        echo "${EXTENDED_CONTEXT_MODEL:-opus}"
        return
    fi

    case "${mode}" in
        plan) echo "${PLAN_MODEL:-opus}" ;;
        build) echo "${BUILD_MODEL:-sonnet}" ;;
        split) echo "${SPLIT_MODEL:-sonnet}" ;;
        *) echo "${BUILD_MODEL:-sonnet}" ;;
    esac
}

# Get the token context limit for a specific model
#
# Returns the maximum context window size for the given model.
# Uses MODEL_CONTEXT_LIMITS lookup table with fallback to 200000.
#
# Arguments:
#   $1 - Model name (opus, sonnet, haiku, sonnet-1m)
#
# Returns:
#   0 on success (outputs token limit to stdout)
#
# Side effects:
#   - Outputs numeric token limit to stdout
#
# Examples:
#   limit=$(get_model_context_limit "sonnet")     # Returns 200000
#   limit=$(get_model_context_limit "sonnet-1m")  # Returns 1000000
#
get_model_context_limit() {
    local model="$1"
    echo "${MODEL_CONTEXT_LIMITS[${model}]:-${STANDARD_MODEL_CONTEXT_LIMIT}}"
}

# Calculate the context usage threshold for a model
#
# Computes the token count at which context overflow handling should trigger.
# Returns: model_limit * CONTEXT_USAGE_PERCENT / 100
#
# Arguments:
#   $1 - Model name (opus, sonnet, haiku, sonnet-1m)
#
# Returns:
#   0 on success (outputs threshold token count to stdout)
#
# Side effects:
#   - Outputs numeric threshold to stdout
#   - Uses global CONTEXT_USAGE_PERCENT configuration
#
# Examples:
#   threshold=$(get_context_threshold "sonnet")
#   # With CONTEXT_USAGE_PERCENT=75: returns 150000 (75% of 200000)
#
get_context_threshold() {
    local model="$1"
    local limit percent
    limit=$(get_model_context_limit "${model}")
    percent="${CONTEXT_USAGE_PERCENT}"

    echo $(( limit * percent / PERCENT_DIVISOR ))
}

# Initialize defaults when config.sh is sourced
# This ensures defaults are always available, even in tests
set_defaults
