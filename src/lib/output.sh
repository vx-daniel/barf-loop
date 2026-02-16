#!/bin/bash
# lib/output.sh - Progress feedback and user output (Tier 1)
set -Eeuo pipefail

# BARF version
readonly BARF_VERSION="0.2.0"

# Colors (disabled if not a terminal)
# Use $'...' syntax for actual escape characters (works with cat/printf, not just echo -e)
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

# Show version
#
# Displays barf version information.
#
# Outputs:
#   Version string to stdout
#
show_version() {
    echo "barf ${BARF_VERSION}"
}

# Show main help
#
# Displays comprehensive CLI usage help with modes, options, and examples.
#
# Outputs:
#   Formatted help text to stdout
#
show_help() {
    cat <<EOF
${BOLD}barf${RESET} - Bash AI-driven Recursive Feedback loop

${BOLD}USAGE:${RESET}
    barf <MODE> [OPTIONS]

${BOLD}MODES:${RESET}
    init     Initialize barf in current directory
    plan     Plan implementation for an issue
    build    Build/implement planned issue
    status   Show progress dashboard
    doctor   Run health check diagnostics

${BOLD}OPTIONS:${RESET}
    --issue=ID     Specific issue ID (default: auto-select)
    --max=N        Max iterations per issue (default: unlimited for build, 1 for plan)
    --batch=N      Process N issues sequentially (default: single issue)
    --model=MODEL  Override model (opus, sonnet, haiku, sonnet-1m)
    --config=FILE  Use custom config file (default: .barfrc)
    -h, --help     Show this help
    -v, --version  Show version

${BOLD}EXAMPLES:${RESET}
    barf build                    # Auto-select and build next issue
    barf build --issue=001        # Build specific issue
    barf plan --batch=10          # Plan next 10 NEW issues
    barf build --issue=001 --max=5  # Build with iteration limit
    barf status                   # Show progress dashboard

${BOLD}EXIT CODES:${RESET}
    0   Success
    1   General error
    2   Invalid usage
    3   Issue not found
    4   Tests failed
    5   Context overflow
    6   Missing dependency
EOF
}

# Show command-specific help
#
# Displays detailed help for a specific mode (init, plan, build, status, doctor).
#
# Arguments:
#   $1 - Mode name
#
# Outputs:
#   Mode-specific help text to stdout
#
show_command_help() {
    local mode="$1"

    case "${mode}" in
        plan)
            cat <<EOF
${BOLD}barf plan${RESET} - Plan implementation for an issue

${BOLD}USAGE:${RESET}
    barf plan [OPTIONS]

${BOLD}DESCRIPTION:${RESET}
    Analyzes issue requirements and creates/updates plans/{issue_id}.md
    with a prioritized task list. Uses Opus model for complex reasoning.

${BOLD}OPTIONS:${RESET}
    --issue=ID     Specific issue ID (default: auto-select)
    --max=N        Max iterations (default: unlimited)
    --model=MODEL  Override model (default: opus)

${BOLD}EXAMPLES:${RESET}
    barf plan                # Plan next NEW issue
    barf plan --issue=002    # Plan specific issue
EOF
            ;;
        build)
            cat <<EOF
${BOLD}barf build${RESET} - Build/implement planned issue

${BOLD}USAGE:${RESET}
    barf build [OPTIONS]

${BOLD}DESCRIPTION:${RESET}
    Implements tasks from plans/{issue_id}.md, runs tests,
    and commits changes. Uses Sonnet model for speed.

${BOLD}OPTIONS:${RESET}
    --issue=ID     Specific issue ID (default: auto-select)
    --max=N        Max iterations (default: unlimited)
    --model=MODEL  Override model (default: sonnet)

${BOLD}EXAMPLES:${RESET}
    barf build                # Build next IN_PROGRESS/PLANNED issue
    barf build --issue=001    # Build specific issue
    barf build --max=10       # Limit to 10 iterations
EOF
            ;;
        status)
            cat <<EOF
${BOLD}barf status${RESET} - Show progress dashboard

${BOLD}USAGE:${RESET}
    barf status [OPTIONS]

${BOLD}DESCRIPTION:${RESET}
    Displays current project progress from PROGRESS.md.
    No iterations are run - read-only operation.

${BOLD}OPTIONS:${RESET}
    --format=FMT   Output format: markdown, text, json (default: markdown)

${BOLD}EXAMPLES:${RESET}
    barf status              # Show dashboard
    barf status --format=json  # JSON output for scripting
EOF
            ;;
        init)
            cat <<EOF
${BOLD}barf init${RESET} - Initialize barf in current directory

${BOLD}USAGE:${RESET}
    barf init

${BOLD}DESCRIPTION:${RESET}
    Creates the necessary files and directories for barf:
    - .barfrc (configuration file)
    - issues/ (issue tracking directory)
    - issues/TEMPLATE.md (issue template)
    - .logs/ (execution logs)
    - AGENTS.md (operational guide)

${BOLD}EXAMPLES:${RESET}
    cd my-project
    barf init
EOF
            ;;
        doctor)
            cat <<EOF
${BOLD}barf doctor${RESET} - Run health check diagnostics

${BOLD}USAGE:${RESET}
    barf doctor

${BOLD}DESCRIPTION:${RESET}
    Verifies your barf installation and project configuration:
    - Checks Bash version (4.0+ required)
    - Validates dependencies (claude, jq)
    - Checks .barfrc configuration
    - Verifies directories (issues/, plans/, .logs/)
    - Reports log file size
    - Detects incomplete work (.working files)

${BOLD}EXAMPLES:${RESET}
    barf doctor                    # Run all health checks
    barf doctor > health.txt       # Save report to file

${BOLD}EXIT CODES:${RESET}
    0   All checks passed (or only warnings)
    1   Critical errors found
EOF
            ;;
        *)
            show_help
            ;;
    esac
}

# Iteration header
#
# Displays formatted header for each iteration showing issue ID, mode, model.
# Includes optional issue title.
#
# Arguments:
#   $1 - Iteration number
#   $2 - Issue ID
#   $3 - Mode (plan, build, split)
#   $4 - Model name
#   $5 - Issue title (optional)
#
# Outputs:
#   Formatted header with Unicode box drawing to stdout
#
iteration_header() {
    local iteration="$1"
    local issue_id="$2"
    local mode="$3"
    local model="$4"
    local issue_title="${5:-}"

    echo ""
    echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
    if [[ -n "${issue_title}" ]]; then
        echo -e "🔨 ${BOLD}Issue ${issue_id}: ${issue_title}${RESET}"
        echo -e "Mode: ${mode} | Model: ${model} | Iteration: ${iteration}"
    else
        echo -e "🔨 ${BOLD}ITERATION ${iteration}${RESET} - Issue ${issue_id}"
        echo -e "Mode: ${mode} | Model: ${model}"
    fi
    echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
    echo ""
}

# Spinner start
#
# Displays loading message with hourglass icon.
# Use with spinner_done or spinner_fail to complete.
#
# Arguments:
#   $1 - Message to display
#
# Side effects:
#   - Outputs to stdout without newline (for inline completion)
#
spinner() {
    local message="$1"
    echo -en "⏳ ${message}... "
}

# Spinner done
#
# Completes spinner with success checkmark and optional duration.
#
# Arguments:
#   $1 - Duration in seconds (optional, default: 0)
#
# Outputs:
#   Completion message with green checkmark to stdout
#
spinner_done() {
    local duration="${1:-0}"
    echo -e "${GREEN}✓${RESET} Done (${duration}s)"
}

# Spinner failed
#
# Completes spinner with failure X and error message.
#
# Arguments:
#   $1 - Error message (default: "Failed")
#
# Outputs:
#   Error message with red X to stdout
#
spinner_fail() {
    local message="${1:-Failed}"
    echo -e "${RED}✗${RESET} ${message}"
}

# Completion summary
#
# Displays success banner when issue completes.
#
# Arguments:
#   $1 - Issue ID
#   $2 - Number of iterations
#
# Outputs:
#   Formatted completion banner to stdout
#
completion_summary() {
    local issue_id="$1"
    local iterations="$2"

    echo ""
    echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
    echo -e "${GREEN}✅ Issue ${issue_id} completed in ${iterations} iteration(s)${RESET}"
    echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
    echo ""
}

# Warning message
#
# Displays yellow warning message to stderr.
#
# Arguments:
#   $* - Warning message
#
# Outputs:
#   Formatted warning to stderr
#
warn() {
    echo -e "${YELLOW}WARNING:${RESET} $*" >&2
}

# Info message
#
# Displays informational message to stderr.
#
# Arguments:
#   $* - Info message
#
# Outputs:
#   Message to stderr
#
info() {
    echo -e "${BLUE}INFO:${RESET} $*"
}
