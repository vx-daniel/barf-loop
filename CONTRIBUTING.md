# Contributing to barf

Thank you for contributing to barf! This document outlines the standards and guidelines for contributing to this project.

## Table of Contents

- [Function Documentation Standard](#function-documentation-standard)
- [Code Quality Guidelines](#code-quality-guidelines)
- [Testing Requirements](#testing-requirements)
- [Pull Request Process](#pull-request-process)

---

## Function Documentation Standard

All functions in barf must have a header comment block that follows this standard format.

### Required Elements

Every function must document:
1. **Brief description** - One-line summary of what the function does
2. **Arguments** - All positional parameters with descriptions
3. **Return values** - Exit codes and their meanings

### Optional Elements

Include when applicable:
- **Longer description** - Additional context, algorithm details, or usage notes
- **Side effects** - Global variables modified, files created, state changes
- **Examples** - Common usage patterns (especially valuable for complex functions)

### Format Template

```bash
# Brief one-line description of what this function does
#
# Optional longer description providing additional context about
# the function's behavior, algorithm, or important implementation details.
#
# Arguments:
#   $1 - Description of first argument (including valid values/formats)
#   $2 - Description of second argument (optional, if applicable)
#
# Returns:
#   0 on success
#   1 on failure (or specific error code with description)
#
# Side effects:
#   - Modifies global variable STATE_VAR
#   - Creates file at specified path
#   - Calls die() on critical errors
#
# Examples:
#   function_name "arg1" "arg2"
#   function_name "complex-example" | process_output
#
function_name() {
    # Implementation
}
```

### Documentation Examples

#### Example 1: Simple Helper Function

```bash
# Calculate percentage from two numbers
#
# Arguments:
#   $1 - Numerator (current value)
#   $2 - Denominator (total value)
#
# Returns:
#   0 on success (prints percentage to stdout)
#   1 if denominator is zero
#
# Examples:
#   pct=$(calculate_percentage 75 100)  # Returns "75"
#
calculate_percentage() {
    local num="$1"
    local denom="$2"

    [[ $denom -eq 0 ]] && return 1
    echo $(( num * 100 / denom ))
}
```

#### Example 2: Complex API Function

```bash
# Lock an issue for exclusive access
#
# Prevents concurrent modification by creating a lock directory
# and moving the issue file to .working extension. This implements
# a filesystem-based locking mechanism using atomic mkdir operations.
#
# Arguments:
#   $1 - Issue ID (e.g., "001", "005-2", must match pattern: ^[0-9]{3}(-[0-9]+)?$)
#
# Returns:
#   0 on success
#   Exits with EXIT_GENERAL_ERROR if already locked or invalid ID
#
# Side effects:
#   - Creates .locks/{id}/ directory atomically
#   - Moves issues/{id}.md to issues/{id}.md.working
#   - Stores PID and timestamp in lock directory files
#   - Sets global ISSUE_LOCKED_ID variable
#
# Examples:
#   issue_lock "001"
#   issue_lock "005-2"  # Split issue
#
issue_lock() {
    local id="$1"
    validate_issue_id "$id" || die "Invalid issue ID: $id"

    # ... implementation
}
```

#### Example 3: Security-Critical Function

```bash
# Validate issue ID format to prevent path traversal attacks
#
# SECURITY: This is the primary defense against directory traversal.
# Issue IDs are used in file paths, so strict validation is critical.
# Only allows: 3-digit numbers (001-999) optionally followed by
# hyphen and split number (001-2, 005-3, etc.).
#
# Arguments:
#   $1 - Issue ID to validate
#
# Returns:
#   0 if valid format (safe to use in file operations)
#   Exits with EXIT_VALIDATION_ERROR on invalid format
#
# Side effects:
#   - Calls die() on validation failure (does not return)
#   - Logs validation failure to error log
#
# Attack vectors prevented:
#   - Path traversal: "../../../etc/passwd"
#   - Null bytes: "001\x00.md"
#   - Shell metacharacters: "001; rm -rf /"
#   - Absolute paths: "/etc/issue"
#
# Examples:
#   validate_issue_id "001"           # Valid
#   validate_issue_id "005-2"         # Valid (split issue)
#   validate_issue_id "../etc/passwd" # Dies with error
#
validate_issue_id() {
    local id="$1"

    if [[ ! $id =~ ^[0-9]{3}(-[0-9]+)?$ ]]; then
        die "${EXIT_VALIDATION_ERROR}" "Invalid issue ID format: $id"
    fi
}
```

### Documentation Priority

When adding documentation to existing code, prioritize in this order:

1. **Security-critical functions** - Functions that handle user input, file paths, validation, or sanitization
2. **Public API functions** - Functions used by external code or users (issue_*, context_*, etc.)
3. **Core utilities** - Frequently-called internal functions
4. **Helper functions** - Internal utilities and formatters

### When Documentation is Required

- **ALWAYS** for security-critical functions
- **ALWAYS** for public API functions
- **ALWAYS** for functions with side effects
- **RECOMMENDED** for all other functions

### When Documentation is Optional

- One-liner utility functions with obvious behavior
- Private helpers with self-explanatory names
- Functions with only local scope and no side effects

---

## Code Quality Guidelines

### Shellcheck Integration

All shell scripts must pass shellcheck validation before merging.

#### Running Shellcheck

```bash
# Check all source files
find src -name "*.sh" -o -name "barf" -exec shellcheck {} +

# Check specific file
shellcheck src/lib/issue.sh

# Auto-fix safe issues (review diff before applying!)
find src -name "*.sh" -exec shellcheck --format=diff {} \; | patch -p1
```

#### Shellcheck Configuration

We use `.shellcheckrc` to disable certain checks that create false positives in bash scripts:

- **SC2034** (Unused variables) - Variables exported/sourced appear unused locally
- **SC1090/SC1091** (Can't follow source) - Dynamic sourcing is intentional
- **SC2155** (Declare and assign separately) - Acceptable pattern for local vars

#### Fixing Shellcheck Issues

**DO fix:**
- Unquoted variables that could cause word splitting
- Missing error checks on critical commands (cd, mv, rm)
- Unsafe temporary file usage
- Incorrect test operators

**DON'T fix in unrelated PRs:**
- Issues already tracked in other issues (#002, #003, etc.)
- Warnings requiring architectural changes
- Style/info level suggestions (unless specifically working on that)

### Magic Numbers Policy

Avoid hardcoded numeric values in code. Extract them to named constants.

#### When to Extract Constants

**ALWAYS extract:**
- Configuration thresholds (75%, 100ms, etc.)
- Retry limits (3 attempts, 5 seconds)
- Buffer sizes (200000 tokens)
- Display dimensions (20 characters, 10 bars)
- System requirements (bash version 4)

**OKAY to keep inline:**
- Mathematical constants in formulas (0, 1, 100 for percentages)
- Array indices for fixed-size arrays
- Single-use values in isolated contexts

#### Constant Naming Convention

```bash
# Use SCREAMING_SNAKE_CASE for constants
readonly DEFAULT_CONTEXT_USAGE_PERCENT=75
readonly MAX_AUTO_SPLITS=3
readonly STANDARD_MODEL_CONTEXT_LIMIT=200000

# Group related constants together
# === Context Management ===
readonly DEFAULT_CONTEXT_USAGE_PERCENT=75
readonly CONTEXT_WARNING_THRESHOLD_PCT=50

# Prefer descriptive names over abbreviations
readonly CONTEXT_BAR_WIDTH=20          # Good
readonly CTX_W=20                       # Bad

# Include units in name when relevant
readonly SPINNER_REFRESH_INTERVAL_SEC=0.1
readonly GRACE_PERIOD_MS=60000
```

#### Using Constants with Environment Overrides

Preserve the ability to override via environment variables:

```bash
# Good: Allows override while providing constant default
CONTEXT_USAGE_PERCENT="${CONTEXT_USAGE_PERCENT:-$DEFAULT_CONTEXT_USAGE_PERCENT}"

# Bad: Hardcoded value, no override possible
CONTEXT_USAGE_PERCENT=75
```

### Defensive Bash Patterns

Follow defensive programming practices:

```bash
# Quote all variable expansions
local file="$1"           # Good
local file=$1             # Bad

# Check command success for critical operations
cd "$dir" || die "Failed to change directory"   # Good
cd "$dir"                                        # Bad

# Use [[ ]] for tests, not [ ]
if [[ -f "$file" ]]; then    # Good (no word splitting)
if [ -f "$file" ]; then      # Okay but less safe

# Prefer ${var} over $var for clarity
echo "${count} items"        # Good
echo "$count items"          # Okay but less clear
```

### Script Structure Standards

```bash
#!/bin/bash
# Brief description of script purpose

# Exit immediately on error
set -euo pipefail

# Constants and readonly variables at top
readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly VERSION="1.0.0"

# Source dependencies
source "${SCRIPT_DIR}/lib/errors.sh" || exit 1
source "${SCRIPT_DIR}/lib/constants.sh" || exit 1

# Global variables (avoid if possible)
declare -g STATE_VAR=""

# Functions (alphabetically or by importance)

# Main function
main() {
    parse_args "$@"
    run_command
}

# Entry point
main "$@"
```

---

## Testing Requirements

All code changes must include tests. We use BATS (Bash Automated Testing System) for testing.

### Running Tests

```bash
# Run all tests
bats tests/unit/*.bats tests/integration/*.bats

# Run specific test suite
bats tests/unit/issue.bats
bats tests/integration/workflow.bats

# Run with verbose output
bats --verbose-run tests/unit/issue.bats
```

### Test Coverage

See `AGENTS.md` for current test coverage metrics. As of writing:
- **Total tests:** 390 (387 pass, 3 skip)
- **Unit tests:** 330+ tests
- **Integration tests:** 60+ tests

### Coverage Requirements

Code coverage is tracked using `kcov`:

```bash
# Run tests with coverage report
./scripts/coverage.sh

# View coverage report
open coverage/merged/index.html
```

**Coverage thresholds:**
- Minimum: 70% overall coverage
- Security functions: 90%+ coverage required
- Public API functions: 80%+ coverage required

### Writing Tests

```bash
# tests/unit/myfunction.bats

@test "function_name handles valid input" {
    run function_name "valid-input"
    assert_success
    assert_output "expected output"
}

@test "function_name rejects invalid input" {
    run function_name "../invalid"
    assert_failure
    assert_output --partial "Invalid"
}
```

### Test Organization

- `tests/unit/` - Unit tests for individual functions
- `tests/integration/` - End-to-end workflow tests
- `tests/fixtures/` - Test data and mock files

---

## Pull Request Process

### Before Submitting

1. **Run all tests:** `bats tests/unit/*.bats tests/integration/*.bats`
2. **Run shellcheck:** `shellcheck src/barf src/lib/*.sh`
3. **Check documentation:** Ensure all new functions are documented
4. **Update AGENTS.md:** If adding operational learnings (keep under 60 lines)
5. **Syntax check:** `bash -n src/barf` and all modified .sh files

### PR Checklist

- [ ] All tests pass
- [ ] Shellcheck passes (or issues documented)
- [ ] New functions have documentation headers
- [ ] Magic numbers extracted to constants
- [ ] No unrelated changes included
- [ ] AGENTS.md updated if needed
- [ ] Issue reference in commit message

### Commit Message Format

```
Brief description of change (50 chars or less)

Longer explanation if needed. Describe the problem this solves,
why the change was made, and any tradeoffs or alternatives considered.

Fixes #123
```

### Review Criteria

PRs will be reviewed for:
- Correctness and functionality
- Test coverage
- Documentation quality
- Code style and shellcheck compliance
- Security implications
- Performance impact

---

## Questions or Issues?

- Create an issue in the tracker
- Check existing documentation in README.md and AGENTS.md
- Review similar functions for patterns and examples

Thank you for contributing to barf!
