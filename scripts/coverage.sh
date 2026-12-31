#!/bin/bash
# Generate test coverage report using kcov

set -euo pipefail

# Colors
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RESET='\033[0m'

COVERAGE_DIR="${COVERAGE_DIR:-coverage}"
COVERAGE_THRESHOLD="${COVERAGE_THRESHOLD:-70}"

echo "=== Running Tests with Coverage ==="
echo ""

# Check for kcov
if ! command -v kcov &>/dev/null; then
    echo -e "${RED}✗ kcov not found${RESET}"
    echo ""
    echo "Install kcov:"
    echo "  Ubuntu/Debian: sudo apt-get install kcov"
    echo "  macOS: brew install kcov"
    echo "  From source: https://github.com/SimonKagstrom/kcov"
    exit 1
fi

# Check for bats
if ! command -v bats &>/dev/null; then
    echo -e "${RED}✗ bats not found${RESET}"
    echo ""
    echo "Install bats:"
    echo "  Ubuntu/Debian: sudo apt-get install bats"
    echo "  macOS: brew install bats-core"
    echo "  From source: https://github.com/bats-core/bats-core"
    exit 1
fi

# Clean previous coverage
rm -rf "$COVERAGE_DIR"
mkdir -p "$COVERAGE_DIR"

coverage_count=0

run_kcov_tests() {
    local label="$1" dir="$2"
    echo "Running ${label} tests..."
    if ls "${dir}"/*.bats &>/dev/null; then
        for test_file in "${dir}"/*.bats; do
            local test_name
            test_name=$(basename "$test_file" .bats)
            echo "  - $test_name"

            if kcov \
                --exclude-path=tests \
                --exclude-path=/tmp \
                --bash-dont-parse-binary-dir \
                "$COVERAGE_DIR/$test_name" \
                bats "$test_file" >/dev/null 2>&1; then
                if find "$COVERAGE_DIR/$test_name" -name "coverage.json" -print -quit 2>/dev/null | grep -q .; then
                    coverage_count=$((coverage_count + 1))
                else
                    echo -e "    ${YELLOW}⚠ kcov ran but produced no coverage data${RESET}"
                fi
            else
                echo -e "    ${YELLOW}⚠ kcov exited non-zero (test may have failed)${RESET}"
            fi
        done
    else
        echo -e "${YELLOW}  No ${label} tests found${RESET}"
    fi
}

run_kcov_tests "unit" "tests/unit"
run_kcov_tests "integration" "tests/integration"

# Merge coverage reports
echo ""
if [ "$coverage_count" -eq 0 ]; then
    echo -e "${RED}✗ No coverage data produced by any test${RESET}"
    echo "  kcov version: $(kcov --version 2>&1 || echo unknown)"
    echo "  Diagnostic: listing coverage dir contents:"
    ls -la "$COVERAGE_DIR"/ 2>/dev/null || echo "  (empty)"
    exit 1
fi

echo "Merging coverage reports ($coverage_count test suites)..."
kcov --merge "$COVERAGE_DIR/merged" "$COVERAGE_DIR"/* 2>/dev/null || {
    echo -e "${RED}✗ Failed to merge coverage reports${RESET}"
    exit 1
}

# Extract coverage percentage
MERGED_COVERAGE=$(find "$COVERAGE_DIR/merged" -name "coverage.json" -print -quit 2>/dev/null)
if [ -n "$MERGED_COVERAGE" ]; then
    COVERAGE=$(grep -oP '"percent_covered":\s*"\K[0-9.]+' "$MERGED_COVERAGE" | tail -1)
else
    echo -e "${RED}✗ Coverage report not found${RESET}"
    exit 1
fi

echo ""
echo "=== Coverage Report ==="
echo "Coverage: $COVERAGE%"
echo "Report: $COVERAGE_DIR/merged/index.html"
echo ""

# Check threshold
if command -v bc &>/dev/null; then
    if (( $(echo "$COVERAGE < $COVERAGE_THRESHOLD" | bc -l) )); then
        echo -e "${RED}✗ Coverage below threshold: $COVERAGE% < $COVERAGE_THRESHOLD%${RESET}"
        exit 1
    else
        echo -e "${GREEN}✓ Coverage meets threshold: $COVERAGE% >= $COVERAGE_THRESHOLD%${RESET}"
    fi
else
    # Fallback to awk if bc not available
    if awk "BEGIN {exit !($COVERAGE < $COVERAGE_THRESHOLD)}"; then
        echo -e "${RED}✗ Coverage below threshold: $COVERAGE% < $COVERAGE_THRESHOLD%${RESET}"
        exit 1
    else
        echo -e "${GREEN}✓ Coverage meets threshold: $COVERAGE% >= $COVERAGE_THRESHOLD%${RESET}"
    fi
fi
