#!/usr/bin/env bash
# Test helper for barf BATS tests

# Paths
export BARF_ROOT="${BATS_TEST_DIRNAME%/tests/*}"
export LIB_DIR="$BARF_ROOT/src/lib"

# Load library under test
load_lib() {
    local lib="$1"
    source "$LIB_DIR/${lib}.sh"
}

# Create isolated test environment
setup_test_env() {
    export TEST_TMPDIR=$(mktemp -d)
    export LOG_FILE="$TEST_TMPDIR/barf.log"
    export ISSUES_DIR="$TEST_TMPDIR/issues"
    export PROGRESS_FILE="$TEST_TMPDIR/PROGRESS.md"
    export FIXTURES_DIR="$BARF_ROOT/tests/fixtures"
    mkdir -p "$ISSUES_DIR"
}

# Copy test .barfrc fixture to test directory
# Usage: setup_test_barfrc [custom_content]
setup_test_barfrc() {
    local custom_content="${1:-}"

    if [[ -n "$custom_content" ]]; then
        # Use custom content
        echo "$custom_content" > "$TEST_TMPDIR/.barfrc"
    elif [[ -f "$FIXTURES_DIR/.barfrc.test" ]]; then
        # Copy from fixture
        cp "$FIXTURES_DIR/.barfrc.test" "$TEST_TMPDIR/.barfrc"
    else
        # Minimal fallback
        cat > "$TEST_TMPDIR/.barfrc" <<'EOF'
CONTEXT_USAGE_PERCENT=75
MAX_AUTO_SPLITS=3
PLAN_MODEL="opus"
BUILD_MODEL="sonnet"
PUSH_STRATEGY="manual"
EOF
    fi
}

# Create a test issue with given state
# Usage: create_test_issue "001" "NEW" "Optional Title"
create_test_issue() {
    local id="$1"
    local state="${2:-NEW}"
    local title="${3:-Test Issue $id}"

    cat > "$ISSUES_DIR/${id}.md" <<EOF
---
id=$id
title=$title
state=$state
parent=
children=
created=2026-01-01
updated=2026-01-01
split_count=0
---

# $title

## Description

Test issue description.
EOF
}

# Create a test issue with specific split count
# Usage: create_test_issue_with_splits "001" "IN_PROGRESS" 3
create_test_issue_with_splits() {
    local id="$1"
    local state="${2:-IN_PROGRESS}"
    local splits="${3:-0}"
    local title="${4:-Test Issue $id}"

    cat > "$ISSUES_DIR/${id}.md" <<EOF
---
id=$id
title=$title
state=$state
parent=
children=
created=2026-01-01
updated=2026-01-01
split_count=$splits
---

# $title

## Description

Test issue description.
EOF
}

# Cleanup test environment
cleanup_test_env() {
    [[ -n "$TEST_TMPDIR" && -d "$TEST_TMPDIR" ]] && rm -rf "$TEST_TMPDIR"
}

# Assert file exists
assert_file_exists() {
    local file="$1"
    [[ -f "$file" ]] || {
        echo "Expected file to exist: $file" >&2
        return 1
    }
}

# Assert file contains string
assert_file_contains() {
    local file="$1"
    local pattern="$2"
    grep -q "$pattern" "$file" || {
        echo "Expected '$pattern' in $file" >&2
        echo "Contents:" >&2
        cat "$file" >&2
        return 1
    }
}

# Assert output contains string
assert_output_contains() {
    local pattern="$1"
    [[ "$output" == *"$pattern"* ]] || {
        echo "Expected output to contain: $pattern" >&2
        echo "Actual output: $output" >&2
        return 1
    }
}

# Assert exit code
assert_status() {
    local expected="$1"
    [[ "$status" -eq "$expected" ]] || {
        echo "Expected status $expected, got $status" >&2
        return 1
    }
}
