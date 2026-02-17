# Production Code Audit Plan: barf-loop

## Executive Summary

**Codebase:** barf-loop - Bash AI-driven Recursive Feedback CLI
**Files Analyzed:** 88 files (~4,737 lines of shell code)
**Overall Assessment:** Good architectural foundation with minor security and quality improvements needed

**Critical Issues:** 1
**High Priority:** 3
**Medium Priority:** 5
**Low Priority:** 8

**Recommendation:** Address critical security issue immediately, implement high-priority improvements before production deployment.

---

## Findings by Category

### 🔴 CRITICAL (Must Fix Before Production)

#### 1. Command Injection via TEST_COMMAND
**File:** `src/barf:381`
**Severity:** CRITICAL
**Impact:** Arbitrary code execution if malicious `.barfrc`

```bash
# VULNERABLE
if eval "$TEST_COMMAND" > ".logs/test_${iteration}.log" 2>&1; then
```

**Risk:** User-controlled command executed with `eval` without validation.

**Fix:**
```bash
# Option 1: Run in subshell without eval (safer)
if bash -c "$TEST_COMMAND" > ".logs/test_${iteration}.log" 2>&1; then

# Option 2: Validate command (more restrictive)
validate_test_command() {
    local cmd="$1"
    # Only allow whitelisted commands
    if [[ "$cmd" =~ ^(bats|npm test|pytest|make test) ]]; then
        return 0
    fi
    die "$EXIT_GENERAL_ERROR" "TEST_COMMAND must be whitelisted command (bats, npm test, pytest, make test)"
}
```

---

### 🟠 HIGH PRIORITY (Security & Reliability)

#### 2. Missing Input Validation on ISSUE_ID
**Files:** `src/barf:519`, `src/lib/issue.sh:various`
**Severity:** HIGH
**Impact:** Path traversal, directory escape

**Current:**
```bash
ISSUE_ID="$1"  # No validation
issue_path=$(get_issue_path "$ISSUE_ID")  # Could be ../../../etc/passwd
```

**Risk:** User can pass `../../../etc/passwd` as issue ID.

**Fix:**
```bash
validate_issue_id() {
    local id="$1"
    # Issue ID must be alphanumeric with optional hyphens
    if [[ ! "$id" =~ ^[a-zA-Z0-9-]+$ ]]; then
        die "$EXIT_INVALID_USAGE" "Invalid issue ID: must be alphanumeric with hyphens only"
    fi
    # Prevent directory traversal
    if [[ "$id" == *".."* ]] || [[ "$id" == *"/"* ]]; then
        die "$EXIT_INVALID_USAGE" "Invalid issue ID: cannot contain .. or /"
    fi
    return 0
}
```

#### 3. Incomplete Error Handling in run_claude_iteration
**File:** `src/barf:156-211`
**Severity:** HIGH
**Impact:** Silent failures, resource leaks

**Issues:**
- Trap cleanup may fail if `claude_pid_file` deleted
- No timeout on Claude execution
- Context overflow detection may miss edge cases

**Fix:**
- Add timeout mechanism: `timeout 3600 claude ...`
- Robust trap cleanup: `trap "rm -f '$claude_pid_file' 2>/dev/null || true" RETURN`
- Validate JSON output before parsing

#### 4. Race Condition in Issue Locking
**File:** `src/lib/issue.sh:280-297`
**Severity:** HIGH
**Impact:** Concurrent modifications, data loss

**Current:**
```bash
if [[ -f "$working_path" ]]; then
    die "$EXIT_GENERAL_ERROR" "Issue $id is already locked"
fi
mv "$path" "$working_path"  # RACE WINDOW HERE
```

**Risk:** Two processes can both check, both pass, both mv (second fails or overwrites).

**Fix:**
```bash
# Use atomic operation with mkdir
issue_lock() {
    local id="$1"
    local lock_dir=".locks"
    mkdir -p "$lock_dir"

    # Atomic lock creation
    if ! mkdir "$lock_dir/$id" 2>/dev/null; then
        die "$EXIT_GENERAL_ERROR" "Issue $id is already locked"
    fi

    # Then move file
    mv "$path" "$working_path"
    log_debug "Locked issue $id"
}
```

---

### 🟡 MEDIUM PRIORITY (Quality & Maintainability)

#### 5. God Function: run_loop
**File:** `src/barf:213-401`
**Lines:** 188 lines
**Complexity:** High (nested conditionals, multiple responsibilities)

**Issues:**
- Handles iteration control, state management, context overflow, validation
- Hard to test, hard to understand
- Single function with 7+ distinct responsibilities

**Fix:** Extract functions:
```bash
run_loop() {
    initialize_loop
    while should_continue_iteration; do
        execute_iteration
        handle_overflow_if_needed
        run_validation_if_configured
    done
    cleanup_and_report
}
```

#### 6. Missing Function Documentation
**Files:** All `src/lib/*.sh`
**Impact:** Poor maintainability

**Current:** Most functions lack header comments

**Fix:** Add documentation standard:
```bash
# Locks an issue for exclusive access
#
# Arguments:
#   $1 - Issue ID (e.g., "001", "005-2")
#
# Returns:
#   0 on success
#   1 if already locked
#
# Side effects:
#   Renames issues/${id}.md to issues/${id}.md.working
#
issue_lock() {
    ...
}
```

#### 7. Magic Numbers Throughout Codebase
**Examples:**
- `src/lib/context.sh:198`: `local max_splits="${MAX_AUTO_SPLITS:-3}"`
- `src/barf:235`: `if [[ $MAX_ITERATIONS -gt 0 && ...`
- Context thresholds, timeouts, retry counts

**Fix:** Define constants at file top:
```bash
# Constants
readonly DEFAULT_MAX_AUTO_SPLITS=3
readonly GRACE_PERIOD_MS=60000
readonly CONTEXT_THRESHOLD_PCT=75
```

#### 8. Inconsistent Error Messages
**Files:** Various
**Examples:**
- Some use `die`, some use `error_*` functions
- Inconsistent formatting

**Fix:** Standardize error format:
```bash
die "$EXIT_CODE" "Error category: specific message
Suggestion: what user should do"
```

#### 9. TODO Comment in Production Code
**File:** `src/lib/agents.sh:61`
```bash
# TODO: Implement section update logic
log_debug "Would update section '$section' in $agents_file"
```

**Fix:** Either implement or document why deferred

---

### 🔵 LOW PRIORITY (Nice-to-Have)

#### 10. Shellcheck Compliance
**Impact:** Code quality, portability

**Status:** No shellcheck validation in CI

**Fix:**
- Add `shellcheck` to CI pipeline
- Fix warnings (SC2086, SC2155, etc.)

#### 11. Test Coverage Measurement
**Current:** 243 tests exist but no coverage metric

**Fix:**
- Add `kcov` or similar for bash coverage
- Target 80%+ coverage on critical paths

#### 12. Missing Integration Tests for End-to-End Workflows
**Status:** Unit tests comprehensive, integration tests minimal

**Fix:** Add tests for:
- Complete plan → build → complete workflow
- Context overflow → split handling
- Multi-issue dependency chains

#### 13. Performance: Repeated File Parsing
**File:** `src/lib/issue.sh:issue_parse_frontmatter`
**Impact:** Called repeatedly for same issue

**Fix:** Cache parsed frontmatter in memory

#### 14. Logging: No Rotation
**File:** `.logs/barf.log` grows indefinitely

**Fix:** Implement log rotation (keep last 10 files, 10MB max each)

#### 15. No Health Check Command
**Fix:** Add `barf doctor` command to validate installation

#### 16. Missing Man Page
**Fix:** Add `man barf` documentation

#### 17. Hardcoded Color Codes
**Files:** Various `\033[` codes scattered

**Fix:** Centralize in `lib/output.sh` as constants

---

## Architecture Review

### ✅ Strengths

1. **Excellent Separation of Concerns**
   - Clear library structure (`lib/errors.sh`, `lib/issue.sh`, etc.)
   - Single responsibility per library

2. **Good Error Handling Pattern**
   - Consistent use of `set -Eeuo pipefail`
   - Exit codes well-defined
   - Custom error functions

3. **Comprehensive Test Suite**
   - 243 tests across 13 test files
   - Good unit test coverage
   - Uses Bats framework (industry standard)

4. **State Machine Design**
   - Clear state transitions (NEW → PLANNED → IN_PROGRESS → COMPLETED)
   - Validation of transitions
   - Frontmatter-based storage

5. **Context Management**
   - Sophisticated overflow detection
   - Automatic splitting strategy
   - Real-time monitoring

### ⚠️ Areas for Improvement

1. **Function Size**
   - `run_loop()` is 188 lines (target: <50)
   - Several functions exceed 100 lines

2. **Global State**
   - Heavy use of global variables (`ISSUE_ID`, `ISSUE_STATE`, etc.)
   - Makes testing harder

3. **Coupling**
   - Some functions tightly coupled to file structure
   - Hard to test in isolation

---

## Production Readiness Checklist

### Security ✅ / ❌
- ❌ Command injection via TEST_COMMAND (CRITICAL)
- ❌ Path traversal via ISSUE_ID validation missing
- ✅ No hardcoded secrets
- ✅ No SQL injection (N/A - file-based)
- ✅ Proper use of `set -Eeuo pipefail`

### Reliability ✅ / ❌
- ❌ Race condition in issue locking
- ✅ Good error handling with custom die() function
- ✅ Comprehensive trap cleanup
- ⚠️ Missing timeout on long-running operations

### Performance ✅ / ❌
- ✅ Efficient file operations
- ✅ Parallel agent execution support
- ⚠️ Repeated frontmatter parsing (optimization opportunity)
- ✅ No obvious bottlenecks

### Testing ✅ / ❌
- ✅ 243 unit tests (comprehensive)
- ✅ Integration test coverage
- ❌ No coverage measurement
- ⚠️ Missing end-to-end workflow tests

### Documentation ✅ / ❌
- ✅ Excellent README
- ✅ AGENTS.md operational guide
- ❌ Missing function documentation
- ❌ No man page
- ⚠️ Inline comments sparse

### Operations ✅ / ❌
- ✅ Structured logging to `.logs/barf.log`
- ❌ No log rotation
- ❌ No health check command
- ✅ Install script provided
- ⚠️ No deployment guide

---

## Implementation Plan

### Phase 1: Critical Security Fixes (Priority: IMMEDIATE)

**Task 1.1: Fix Command Injection**
- File: `src/barf:381`
- Change: Replace `eval "$TEST_COMMAND"` with validated execution
- Test: Create test with malicious TEST_COMMAND, verify rejection

**Task 1.2: Add Issue ID Validation**
- File: `src/lib/core.sh` (new function `validate_issue_id`)
- Change: Add regex validation, path traversal protection
- Test: Try `../../../etc/passwd` as issue ID, verify error

### Phase 2: High-Priority Reliability (Priority: Before Production)

**Task 2.1: Fix Race Condition in Locking**
- File: `src/lib/issue.sh:280-297`
- Change: Use atomic `mkdir` for lock creation
- Test: Parallel lock attempts, verify only one succeeds

**Task 2.2: Add Timeout to Claude Execution**
- File: `src/barf:156-211`
- Change: Wrap claude call in `timeout` command
- Test: Mock hanging Claude process, verify timeout

**Task 2.3: Improve Error Handling**
- Files: `src/barf`, `src/lib/*.sh`
- Change: Add trap cleanup robustness
- Test: Verify cleanup on SIGINT, SIGTERM

### Phase 3: Code Quality (Priority: Medium)

**Task 3.1: Refactor run_loop() God Function**
- File: `src/barf:213-401`
- Change: Extract sub-functions
- Test: Verify all existing tests still pass

**Task 3.2: Add Function Documentation**
- Files: All `src/lib/*.sh`
- Change: Add header comments to all functions
- Test: Generate documentation, verify completeness

**Task 3.3: Replace Magic Numbers with Constants**
- Files: Various
- Change: Define constants at file top
- Test: Verify behavior unchanged

### Phase 4: Production Infrastructure (Priority: Low)

**Task 4.1: Add Shellcheck to CI**
- File: `.github/workflows/test.yml` (if exists)
- Change: Add shellcheck step
- Test: Verify workflow passes

**Task 4.2: Add Health Check Command**
- File: `src/barf` (new mode: `doctor`)
- Change: Check dependencies, validate config
- Test: Run `barf doctor`, verify output

**Task 4.3: Implement Log Rotation**
- File: `src/lib/log.sh`
- Change: Rotate logs on size threshold
- Test: Generate large log, verify rotation

---

## Critical Files to Modify

1. **`src/barf`** (547 lines)
   - Line 381: TEST_COMMAND execution fix
   - Line 213-401: run_loop refactoring
   - Line 519: Add ISSUE_ID validation call

2. **`src/lib/issue.sh`** (402 lines)
   - Lines 280-297: Fix locking race condition
   - Add function documentation headers

3. **`src/lib/core.sh`** (100 lines)
   - Add `validate_issue_id()` function
   - Add `validate_test_command()` function

4. **`src/lib/config.sh`** (164 lines)
   - Call validation functions in `load_config()`

5. **`tests/unit/*.bats`**
   - Add security tests for validation
   - Add concurrency tests for locking

---

## Verification Plan

### Security Verification
```bash
# Test 1: Command injection blocked
echo 'TEST_COMMAND="echo hacked && rm -rf /"' >> .barfrc
barf build --issue=001  # Should error, not execute

# Test 2: Path traversal blocked
barf plan --issue="../../../etc/passwd"  # Should error

# Test 3: Race condition test
for i in {1..10}; do
    barf build --issue=001 &
done
wait
# Verify only one succeeded
```

### Regression Testing
```bash
# Run full test suite
bats tests/unit/*.bats
bats tests/integration/*.bats

# Should show 243+ tests passing
```

### Performance Verification
```bash
# Measure before/after
time barf plan --issue=001
time barf build --issue=001

# Should not regress
```

---

## Timeline Estimate

- **Phase 1 (Critical):** 2-3 hours
- **Phase 2 (High):** 4-6 hours
- **Phase 3 (Medium):** 6-8 hours
- **Phase 4 (Low):** 4-6 hours

**Total:** 16-23 hours for complete production readiness

---

## Recommended Approach

1. **Fix critical security issues FIRST** (Phase 1)
2. **Deploy to staging**, run integration tests
3. **Fix high-priority reliability** (Phase 2)
4. **Production deployment** with monitoring
5. **Quality improvements** in next sprint (Phase 3)
6. **Infrastructure additions** as time permits (Phase 4)

**DO NOT deploy to production until Phase 1 and Phase 2 complete.**
