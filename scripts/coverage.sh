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

# Run unit tests with coverage
echo "Running unit tests..."
if ls tests/unit/*.bats &>/dev/null; then
    for test_file in tests/unit/*.bats; do
        test_name=$(basename "$test_file" .bats)
        echo "  - $test_name"

        kcov \
            --exclude-path=tests \
            --exclude-path=/tmp \
            --bash-dont-parse-binary-dir \
            "$COVERAGE_DIR/$test_name" \
            bats "$test_file" >/dev/null 2>&1 || true
    done
else
    echo -e "${YELLOW}  No unit tests found${RESET}"
fi

# Run integration tests with coverage
echo "Running integration tests..."
if ls tests/integration/*.bats &>/dev/null; then
    for test_file in tests/integration/*.bats; do
        test_name=$(basename "$test_file" .bats)
        echo "  - $test_name"

        kcov \
            --exclude-path=tests \
            --exclude-path=/tmp \
            --bash-dont-parse-binary-dir \
            "$COVERAGE_DIR/$test_name" \
            bats "$test_file" >/dev/null 2>&1 || true
    done
else
    echo -e "${YELLOW}  No integration tests found${RESET}"
fi

# Merge coverage reports
echo ""
echo "Merging coverage reports..."
kcov --merge "$COVERAGE_DIR/merged" "$COVERAGE_DIR"/* 2>/dev/null || {
    echo -e "${RED}✗ Failed to merge coverage reports${RESET}"
    exit 1
}

# Extract coverage percentage
if [ -f "$COVERAGE_DIR/merged/coverage.json" ]; then
    COVERAGE=$(grep -oP 'percent_covered":\K[0-9.]+' "$COVERAGE_DIR/merged/coverage.json" | head -1)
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
