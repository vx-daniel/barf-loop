# Tooling Engineer Review: Barf Implementation Plan

**Reviewer**: Tooling Engineer Specialist
**Date**: 2026-02-04
**Overall Assessment**: 6/10 - Conceptually sound but implementation-critical gaps

---

## Executive Summary

The plan demonstrates solid architectural thinking with clean separation of concerns, but has **critical gaps** in module design, configuration validation, error recovery, and dependency management.

---

## 1. Module Architecture

### Critical Issue: Circular Dependency Risk

```bash
# lib/issue.sh needs dashboard.sh for progress calculation
# lib/dashboard.sh needs issue.sh for parsing
# lib/context.sh needs issue.sh for metadata updates
# lib/issue.sh needs context.sh for split validation
```

### Recommendation: Introduce lib/core.sh

```bash
# lib/core.sh - No dependencies
parse_frontmatter() { ... }
write_frontmatter() { ... }
validate_issue_id() { ... }
get_issue_path() { ... }

# lib/issue.sh - Depends on: core.sh
# lib/context.sh - Depends on: core.sh, issue.sh
# lib/dashboard.sh - Depends on: core.sh, issue.sh
```

### Issue: Missing Error Propagation Module

Context overflow handling intermixes orchestration logic with error handling.

```bash
# lib/errors.sh
ERROR_CODES=(
    [CONTEXT_OVERFLOW]=10
    [SPLIT_FAILED]=11
    [VALIDATION_FAILED]=12
    [ISSUE_NOT_FOUND]=13
)

die() {
    local code=$1; shift
    log_error "$@"
    exit "${ERROR_CODES[$code]:-1}"
}
```

---

## 2. Configuration System

### Critical Issue: No Configuration Validation

`.barfrc` has no validation. Invalid configs cause runtime failures.

```bash
validate_config() {
    [[ "$CONTEXT_THRESHOLD" =~ ^[0-9]+$ ]] || \
        die CONFIG_INVALID "CONTEXT_THRESHOLD must be numeric"

    (( CONTEXT_THRESHOLD >= 50000 && CONTEXT_THRESHOLD <= 500000 )) || \
        die CONFIG_INVALID "CONTEXT_THRESHOLD must be 50k-500k"

    [[ -d "$ISSUES_DIR" ]] || \
        die CONFIG_INVALID "ISSUES_DIR does not exist"
}
```

### Issue: No Configuration Precedence

Missing: defaults -> .barfrc -> environment -> CLI flags

```bash
load_config() {
    # 1. Hardcoded defaults
    CONTEXT_THRESHOLD=150000

    # 2. Project .barfrc
    [[ -f .barfrc ]] && source .barfrc

    # 3. User override ~/.config/barf/config
    [[ -f ~/.config/barf/config ]] && source ~/.config/barf/config

    # 4. Environment variables
    : "${CONTEXT_THRESHOLD:=${BARF_CONTEXT_THRESHOLD:-$CONTEXT_THRESHOLD}}"

    validate_config
}
```

---

## 3. Plugin/Extension Points

### Issue: No Plugin Hook System

Adding new modes requires modifying main script.

```bash
# plugins/custom.plugin.sh exports:
plugin_name() { echo "custom"; }
plugin_description() { echo "Custom analysis mode"; }
plugin_model() { echo "opus"; }
plugin_prompt() { echo "prompts/PROMPT_custom.md"; }
plugin_iteration() { ... }

# lib/plugins.sh
discover_plugins() {
    for plugin in plugins/*.plugin.sh; do
        source "$plugin"
        register_plugin "$(plugin_name)"
    done
}
```

---

## 4. Error Handling

### Issue: No Structured Error Recovery

Context overflow has retry logic, but other errors just mark STUCK.

```bash
# lib/retry.sh
retry_with_backoff() {
    local max_attempts=$1; shift
    local backoff=1
    local attempt=1

    while (( attempt <= max_attempts )); do
        if "$@"; then return 0; fi
        sleep "$backoff"
        backoff=$((backoff * 2))
        ((attempt++))
    done
    return 1
}
```

### Issue: No Partial State Recovery

If iteration crashes mid-execution, state is inconsistent.

```bash
# lib/transaction.sh
transaction_begin() {
    echo "$(date +%s) BEGIN iteration=$ITERATION issue=$ISSUE_ID" >> .barf.txlog
}

transaction_checkpoint() {
    local phase=$1
    echo "$(date +%s) CHECKPOINT phase=$phase" >> .barf.txlog
}

transaction_recover() {
    local last_line=$(tail -n1 .barf.txlog 2>/dev/null)
    if [[ "$last_line" =~ CHECKPOINT ]]; then
        log_warn "Incomplete transaction detected, recovering..."
    fi
}
```

### Issue: Silent Failures in Pipeline

`envsubst < "$PROMPT_FILE" | claude -p ...` - if envsubst fails, pipeline continues.

```bash
validate_prompt_vars() {
    local prompt_file=$1
    local required_vars=$(grep -oP '\$\{?\K[A-Z_]+(?=\}?)' "$prompt_file")

    for var in $required_vars; do
        [[ -n "${!var:-}" ]] || die PROMPT_INVALID "Missing variable: $var"
    done
}
```

---

## 5. Testing Strategy

### Issue: No Test Isolation Strategy

Tests will interfere with each other if they modify shared state.

```bash
# tests/helpers/setup.bash
setup() {
    export BARF_TEST_MODE=1
    export TEST_TMPDIR=$(mktemp -d)
    export ISSUES_DIR="$TEST_TMPDIR/issues"
    mkdir -p "$ISSUES_DIR"
    cp -r tests/fixtures/test_issues/* "$ISSUES_DIR/"
}

teardown() {
    [[ -n "$TEST_TMPDIR" ]] && rm -rf "$TEST_TMPDIR"
}
```

### Issue: No Claude CLI Mock Strategy

```bash
# tests/helpers/mock_claude.bash
mock_claude() {
    local scenario=$1
    cat > "$TEST_TMPDIR/bin/claude" <<'EOF'
#!/bin/bash
case "$MOCK_SCENARIO" in
    success) cat tests/fixtures/claude_responses/success.json ;;
    context_overflow) cat tests/fixtures/claude_responses/overflow.json ;;
esac
EOF
    chmod +x "$TEST_TMPDIR/bin/claude"
    export PATH="$TEST_TMPDIR/bin:$PATH"
    export MOCK_SCENARIO="$scenario"
}
```

---

## 6. Dependencies Management

### Issue: No Runtime Dependency Checks

```bash
check_dependencies() {
    local missing=()
    for cmd in jq envsubst bats; do
        command -v "$cmd" >/dev/null || missing+=("$cmd")
    done

    if (( ${#missing[@]} > 0 )); then
        die "Missing dependencies: ${missing[*]}"
    fi
}
```

### Issue: No Claude CLI Version Check

Different versions have different JSON output formats.

```bash
check_claude_version() {
    command -v claude >/dev/null || die "claude CLI not found"
    local version=$(claude --version 2>&1 | grep -oP '[\d.]+' | head -n1)
    [[ "$(printf '%s\n' "1.0.0" "$version" | sort -V | head -n1)" == "1.0.0" ]] || \
        die "claude CLI >= 1.0.0 required"
}
```

---

## 7. Additional Concerns

### No Logging Framework

```bash
# lib/log.sh
LOG_LEVEL=${LOG_LEVEL:-INFO}
LOG_LEVELS=([DEBUG]=0 [INFO]=1 [WARN]=2 [ERROR]=3)

log() {
    local level=$1; shift
    printf '[%s] %s: %s\n' "$(date +%Y-%m-%d\ %H:%M:%S)" "$level" "$*" | tee -a .logs/barf.log >&2
}
```

### No Performance Metrics

```bash
record_iteration() {
    local issue_id=$1 duration=$2 tokens=$3
    echo "$(date +%s),$issue_id,$duration,$tokens,$ITERATION" >> .barf_metrics.csv
}
```

---

## Risk Assessment

| Risk | Severity | Likelihood | Priority |
|------|----------|------------|----------|
| Circular dependencies | HIGH | MEDIUM | **P0** |
| Config validation missing | HIGH | HIGH | **P0** |
| No error recovery | HIGH | MEDIUM | **P1** |
| Test isolation broken | MEDIUM | HIGH | **P1** |
| No plugin system | MEDIUM | LOW | **P2** |
| Claude CLI version mismatch | HIGH | LOW | **P1** |

---

## Recommendations for Phase 1.1

1. Add `lib/core.sh` and `lib/errors.sh` to break circular dependencies
2. Implement full config validation before any loop logic
3. Build `tests/helpers/{setup,mock_claude}.bash` infrastructure first
4. Add dependency checks to bootstrap
5. Create logging framework early

**Estimate impact:** These changes add ~1-2 days to Phase 1.1 but prevent 2-4 weeks of rework later.
