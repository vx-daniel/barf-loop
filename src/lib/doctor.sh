#!/bin/bash
# lib/doctor.sh - Health check and diagnostics (Tier 2)
set -Eeuo pipefail

# Source constants
source "${BASH_SOURCE%/*}/constants.sh"

# Check system health and configuration
#
# Validates the barf installation and runtime environment.
# Checks: Bash version (>=4), dependencies (claude, jq), configuration validity,
# directory structure, log file size, and incomplete work ( files).
#
# Returns:
#   0 on success (no errors)
#   1 if critical errors found
#
# Side effects:
#   - Prints detailed diagnostic output to stdout
#   - Counts and reports errors and warnings
#
# Examples:
#   run_health_check
#
run_health_check() {
    echo "=== barf Health Check ==="
    echo ""

    local errors=0
    local warnings=0

    # Check bash version
    echo -n "Checking Bash version... "
    if ((BASH_VERSINFO[0] >= 4)); then
        echo "✓ $(bash --version | head -1)"
    else
        echo "✗ Bash 4.0+ required (found: ${BASH_VERSION})"
        errors=$((errors + 1))
    fi

    # Check dependencies
    echo -n "Checking dependencies... "
    local missing=()
    for cmd in claude jq; do
        if ! command -v "${cmd}" &>/dev/null; then
            missing+=("${cmd}")
        fi
    done

    if [[ ${#missing[@]} -eq 0 ]]; then
        echo "✓ All dependencies found"
    else
        echo "✗ Missing: ${missing[*]}"
        errors=$((errors + 1))
    fi

    # Check configuration
    echo -n "Checking .barfrc... "
    if [[ -f ".barfrc" ]]; then
        # Try to load config (capture both stdout and stderr)
        local config_check
        if config_check=$(
            set -Eeuo pipefail
            # shellcheck source=/dev/null
            source ".barfrc" 2>&1
            # Basic validation
            [[ -n "${CONTEXT_USAGE_PERCENT:-}" ]] && \
            [[ -n "${ISSUES_DIR:-}" ]]
        ); then
            echo "✓ Configuration valid"
        else
            echo "✗ Configuration invalid (syntax error or missing required vars)"
            errors=$((errors + 1))
        fi
    else
        echo "⚠ Not found (run: barf init)"
        warnings=$((warnings + 1))
    fi

    # Check directories
    echo -n "Checking directories... "
    local missing_dirs=()
    for dir in "${ISSUES_DIR:-issues}" "${PLAN_DIR:-plans}" ".logs"; do
        if [[ ! -d "${dir}" ]]; then
            missing_dirs+=("${dir}")
        fi
    done

    if [[ ${#missing_dirs[@]} -eq 0 ]]; then
        echo "✓ All directories exist"
    else
        echo "⚠ Missing: ${missing_dirs[*]}"
        warnings=$((warnings + 1))
    fi

    # Check log file size
    echo -n "Checking log file... "
    local log_file="${LOG_FILE:-.logs/barf.log}"
    if [[ -f "${log_file}" ]]; then
        local size
        size=$(du -h "${log_file}" 2>/dev/null | cut -f1)
        echo "✓ Size: ${size}"

        # Warn if large
        local bytes
        bytes=$(stat -c%s "${log_file}" 2>/dev/null || stat -f%z "${log_file}" 2>/dev/null || echo 0)
        if [[ ${bytes} -gt "${MAX_LOG_FILE_SIZE_BYTES}" ]]; then  # 50MB
            echo "  ⚠ Log file is large (>50MB). Consider rotation settings."
            warnings=$((warnings + 1))
        fi
    else
        echo "✓ No log file"
    fi

    # Check for .working files
    echo -n "Checking for incomplete work... "
    local working_files=0
    if [[ -d "${ISSUES_DIR:-issues}" ]]; then
        working_files=$(find "${ISSUES_DIR:-issues}" -name "*.working" 2>/dev/null | wc -l | tr -d ' ')
    fi

    if [[ ${working_files} -eq 0 ]]; then
        echo "✓ No incomplete work"
    else
        echo "⚠ Found ${working_files} .working file(s) - incomplete work detected"
        echo "  Issue may be mid-update. Run barf to recover."
        warnings=$((warnings + 1))
    fi

    # Summary
    echo ""
    echo "=== Summary ==="
    if [[ ${errors} -eq 0 && ${warnings} -eq 0 ]]; then
        echo "✓ All checks passed"
        return 0
    elif [[ ${errors} -eq 0 ]]; then
        echo "⚠ ${warnings} warning(s)"
        return 0
    else
        echo "✗ ${errors} error(s), ${warnings} warning(s)"
        return 1
    fi
}
