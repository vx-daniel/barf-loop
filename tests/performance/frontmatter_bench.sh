#!/bin/bash
# Benchmark frontmatter parsing with and without cache
#
# Measures the performance improvement from in-memory caching of
# parsed frontmatter data. Creates 100 test issues and compares
# timing for single access, repeated access, and batch operations.
#
# Usage:
#   ./tests/performance/frontmatter_bench.sh
#
# Expected results (approximate):
#   - Single access: 30% faster with cache
#   - Repeated access (10x): 70% faster with cache
#   - Best gains when same issue accessed multiple times

set -euo pipefail

# Load libraries
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

source "$PROJECT_ROOT/src/lib/errors.sh"
source "$PROJECT_ROOT/src/lib/log.sh"
source "$PROJECT_ROOT/src/lib/core.sh"
source "$PROJECT_ROOT/src/lib/issue.sh"

# Create temporary test directory
TEST_DIR=$(mktemp -d)
trap 'rm -rf "$TEST_DIR"' EXIT

ISSUES_DIR="$TEST_DIR/issues"
mkdir -p "$ISSUES_DIR"

echo "==================================="
echo "Frontmatter Parsing Benchmark"
echo "==================================="
echo ""

# Create 100 test issues
echo "Creating 100 test issues..."
for i in $(seq 1 100); do
    id=$(printf '%03d' $i)
    cat > "$ISSUES_DIR/${id}.md" <<EOF
---
id=$id
title=Test Issue $i
state=NEW
parent=
children=
created=2026-02-05
updated=2026-02-05
split_count=0
---
# Test Issue $i

This is a test issue for benchmarking frontmatter parsing performance.

## Description

Testing cache performance improvements.
EOF
done

echo "Done. Starting benchmarks..."
echo ""

# Benchmark 1: Without cache (single access)
echo "==================================="
echo "Benchmark 1: Without Cache"
echo "==================================="
echo "Accessing 100 issues once each..."

ISSUE_CACHE_ENABLED=0
start=$(date +%s%N)
for i in $(seq 1 100); do
    issue_get_state "$(printf '%03d' $i)" >/dev/null
done
end=$(date +%s%N)
no_cache_time=$(( (end - start) / 1000000 ))

echo "Time: ${no_cache_time}ms"
echo ""

# Benchmark 2: With cache (single access)
echo "==================================="
echo "Benchmark 2: With Cache"
echo "==================================="
echo "Accessing 100 issues once each..."

ISSUE_CACHE_ENABLED=1
# Clear cache from any previous operations
declare -gA ISSUE_CACHE=()

start=$(date +%s%N)
for i in $(seq 1 100); do
    issue_get_state "$(printf '%03d' $i)" >/dev/null
done
end=$(date +%s%N)
with_cache_time=$(( (end - start) / 1000000 ))

echo "Time: ${with_cache_time}ms"
echo ""

# Calculate improvement for single access
if [[ $no_cache_time -gt 0 ]]; then
    improvement=$(( 100 - (with_cache_time * 100 / no_cache_time) ))
    echo "Improvement: ${improvement}% faster"
else
    echo "Improvement: Unable to calculate"
fi
echo ""

# Benchmark 3: Repeated access (cache benefit)
echo "==================================="
echo "Benchmark 3: Repeated Access (10x)"
echo "==================================="
echo "Accessing 100 issues 10 times each..."

ISSUE_CACHE_ENABLED=1
# Clear cache
declare -gA ISSUE_CACHE=()

start=$(date +%s%N)
for iter in $(seq 1 10); do
    for i in $(seq 1 100); do
        issue_get_state "$(printf '%03d' $i)" >/dev/null
    done
done
end=$(date +%s%N)
repeated_cache_time=$(( (end - start) / 1000000 ))

echo "Time: ${repeated_cache_time}ms"
echo ""

# Estimate without cache (would take ~10x single access time)
estimated_no_cache=$((no_cache_time * 10))
echo "Estimated without cache: ${estimated_no_cache}ms"

if [[ $estimated_no_cache -gt 0 ]]; then
    repeated_improvement=$(( 100 - (repeated_cache_time * 100 / estimated_no_cache) ))
    echo "Improvement: ${repeated_improvement}% faster"
else
    echo "Improvement: Unable to calculate"
fi
echo ""

# Summary
echo "==================================="
echo "Summary"
echo "==================================="
echo ""
printf "%-25s %10s %10s %10s\n" "Scenario" "Time (ms)" "Est. No Cache" "Improvement"
printf "%-25s %10s %10s %10s\n" "-------------------------" "----------" "-------------" "-----------"
printf "%-25s %10d %10d %9d%%\n" "Single access (100x)" "$with_cache_time" "$no_cache_time" "$improvement"
printf "%-25s %10d %10d %9d%%\n" "Repeated access (1000x)" "$repeated_cache_time" "$estimated_no_cache" "$repeated_improvement"
echo ""

# Verify acceptance criteria
echo "==================================="
echo "Acceptance Criteria Check"
echo "==================================="
echo ""

if [[ $improvement -ge 20 ]]; then
    echo "✅ Single access improvement: ${improvement}% (target: >20%)"
else
    echo "⚠️  Single access improvement: ${improvement}% (target: >20%)"
fi

if [[ $repeated_improvement -ge 30 ]]; then
    echo "✅ Repeated access improvement: ${repeated_improvement}% (target: >30%)"
else
    echo "⚠️  Repeated access improvement: ${repeated_improvement}% (target: >30%)"
fi

echo ""
echo "Benchmark complete!"
