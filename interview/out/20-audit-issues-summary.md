# Production Audit Issues Summary

**Date:** 2026-02-05
**Issues Created:** 7 (002-008)
**Priority Breakdown:** 4 Critical/High, 1 Medium, 2 for reference

---

## Quick Reference

| Issue | Title | Priority | Effort | Type |
|-------|-------|----------|--------|------|
| #002 | Fix Command Injection in TEST_COMMAND | 🔴 CRITICAL | 30 min | Security |
| #003 | Add Input Validation for ISSUE_ID | 🔴 CRITICAL | 30 min | Security |
| #004 | Fix Race Condition in Locking | 🔴 CRITICAL | 1 hour | Reliability |
| #005 | Add Security Test Suite | 🔴 CRITICAL | 2 hours | Testing |
| #006 | Add Integration Tests for CLI | 🟠 HIGH | 4 hours | Testing |
| #007 | Add Timeout for Claude Execution | 🟠 HIGH | 1 hour | Reliability |
| #008 | Refactor run_loop God Function | 🟡 MEDIUM | 3 hours | Quality |

**Total Effort:** ~12 hours (Phase 1+2: ~8 hours)

---

## Implementation Priority

### Phase 1: Security (MUST DO) - 4 hours
**Status:** ❌ BLOCKING PRODUCTION

Fix these before ANY production deployment:

1. **Issue #002** - Command Injection (30 min)
   - Replace `eval TEST_COMMAND` with validated execution
   - Whitelist safe commands (bats, npm test, etc.)
   - Files: `src/barf:381`, `src/lib/core.sh`

2. **Issue #003** - Input Validation (30 min)
   - Validate ISSUE_ID format (alphanumeric + hyphens)
   - Prevent path traversal (`..`, `/`)
   - Files: `src/lib/core.sh`, `src/barf:519`

3. **Issue #004** - Race Condition (1 hour)
   - Use atomic `mkdir` for locking
   - Add stale lock detection
   - Files: `src/lib/issue.sh:280-297`

4. **Issue #005** - Security Tests (2 hours)
   - Create `tests/unit/security.bats`
   - 25+ security tests
   - Test injection, traversal, validation

**Verification:**
```bash
# After Phase 1
bats tests/unit/security.bats  # Should pass all tests
barf plan --issue='../../../etc/passwd'  # Should error
TEST_COMMAND='rm -rf /' barf build  # Should error
```

### Phase 2: Testing (RECOMMENDED) - 4 hours
**Status:** ⚠️ HIGH PRIORITY

Add before production for confidence:

5. **Issue #006** - Integration Tests (4 hours)
   - Test main CLI workflows
   - Mock Claude execution
   - End-to-end scenarios
   - Files: `tests/integration/*.bats`

6. **Issue #007** - Timeout Protection (1 hour)
   - Add CLAUDE_TIMEOUT config
   - Wrap execution with `timeout` command
   - Files: `src/barf:170-194`

**Verification:**
```bash
# After Phase 2
bats tests/integration/*.bats  # 30+ tests pass
CLAUDE_TIMEOUT=5 barf plan --issue=001  # Times out correctly
```

### Phase 3: Quality (OPTIONAL) - 3 hours
**Status:** ✅ NICE TO HAVE

Improve maintainability:

7. **Issue #008** - Refactor run_loop (3 hours)
   - Extract 6+ functions from 188-line god function
   - Each function <50 lines
   - Single responsibility
   - Files: `src/barf:213-401`

**Note:** Do NOT do this without #006 tests first!

---

## Dependencies

```
Phase 1 (Security)
  #002 ─┐
  #003 ─┼─→ #005 (Security Tests)
  #004 ─┘

Phase 2 (Testing)
  #005 ─→ #006 (Integration Tests)
  #006 ─→ #007 (Timeout - can test with integration tests)

Phase 3 (Quality)
  #006 ─→ #008 (Need tests before refactoring!)
```

---

## Issue Details

### #002: Fix Command Injection 🔴

**Problem:**
```bash
eval "$TEST_COMMAND"  # User-controlled input!
```

**Risk:** Arbitrary code execution

**Fix:**
```bash
validate_test_command() {
    local cmd_name=$(echo "$1" | awk '{print $1}')
    case "$cmd_name" in
        bats|npm|pytest|make) return 0 ;;
        *) die "Unsafe command: $cmd_name" ;;
    esac
}
```

**Impact:** CRITICAL - Full system compromise possible

---

### #003: Add Input Validation 🔴

**Problem:**
```bash
ISSUE_ID="$1"  # No validation!
# Can be: ../../../etc/passwd
```

**Risk:** Path traversal, directory escape

**Fix:**
```bash
validate_issue_id() {
    [[ "$1" =~ ^[a-zA-Z0-9-]+$ ]] || die "Invalid ID"
    [[ "$1" != *".."* ]] || die "Path traversal detected"
}
```

**Impact:** CRITICAL - Can read/write arbitrary files

---

### #004: Fix Race Condition 🔴

**Problem:**
```bash
if [[ -f "$working_path" ]]; then die; fi
mv "$path" "$working_path"  # RACE WINDOW
```

**Risk:** Concurrent modification, data corruption

**Fix:**
```bash
# Use atomic mkdir for locking
if ! mkdir ".locks/$id" 2>/dev/null; then
    die "Already locked"
fi
mv "$path" "$working_path"
```

**Impact:** HIGH - Data loss in concurrent scenarios

---

### #005: Security Test Suite 🔴

**Problem:** 0 security tests exist

**Risk:** Regressions not caught

**Fix:** Create `tests/unit/security.bats` with:
- Command injection tests (8 tests)
- Path traversal tests (5 tests)
- Input validation tests (5 tests)
- File operation tests (3 tests)

**Impact:** CRITICAL - Prevents future vulnerabilities

---

### #006: Integration Tests 🟠

**Problem:** Main CLI (547 lines) has 0% coverage

**Risk:** Unknown bugs in critical paths

**Fix:** Add `tests/integration/*.bats`:
- Workflow tests (10 tests)
- Context overflow tests (5 tests)
- Argument parsing tests (5 tests)
- Error handling tests (5 tests)
- Crash recovery tests (3 tests)

**Impact:** HIGH - Low confidence in changes

---

### #007: Timeout Protection 🟠

**Problem:** No timeout on Claude execution

**Risk:** Indefinite hangs

**Fix:**
```bash
timeout --kill-after=30 "$CLAUDE_TIMEOUT" \
    claude -p --model "$model" ...
```

**Impact:** MEDIUM - Poor UX, but not security issue

---

### #008: Refactor run_loop 🟡

**Problem:** 188-line god function with 7 responsibilities

**Risk:** Hard to test, understand, modify

**Fix:** Extract functions:
- `initialize_loop()` - Setup
- `should_continue_iteration()` - Control
- `handle_state_transition()` - State
- `check_plan_completion()` - Plan detection
- `handle_context_overflow()` - Overflow
- `run_validation_if_configured()` - Tests
- `run_loop()` - Orchestration (now ~40 lines)

**Impact:** MEDIUM - Maintainability

---

## Testing Strategy

### Security Tests (#002, #003, #004, #005)

```bash
# tests/unit/security.bats
@test "rejects command injection" {
    TEST_COMMAND='rm -rf /'
    run validate_test_command "$TEST_COMMAND"
    [ "$status" -ne 0 ]
}

@test "rejects path traversal" {
    run validate_issue_id '../../../etc/passwd'
    [ "$status" -ne 0 ]
}

@test "prevents race condition" {
    issue_lock "001" &
    issue_lock "001" &
    wait
    # Only one should succeed
}
```

### Integration Tests (#006)

```bash
# tests/integration/workflow.bats
@test "plan → build → complete workflow" {
    barf plan --issue=001 --max=1
    [ "$(issue_get_state '001')" = "PLANNED" ]

    barf build --issue=001 --max=1
    [ "$(issue_get_state '001')" = "IN_PROGRESS" ]
}
```

---

## Success Criteria

### Phase 1 Complete When:
- ✅ All security tests pass
- ✅ Command injection blocked
- ✅ Path traversal blocked
- ✅ Race condition fixed
- ✅ No security vulnerabilities in audit

### Phase 2 Complete When:
- ✅ 30+ integration tests pass
- ✅ Main CLI >60% coverage
- ✅ Timeout protection works
- ✅ End-to-end workflows tested

### Production Ready When:
- ✅ Phase 1 + 2 complete
- ✅ All 300+ tests pass
- ✅ Manual testing successful
- ✅ Deployment guide written

---

## Timeline

### Aggressive (3-4 days)
- **Day 1:** Issues #002, #003, #004 (security fixes)
- **Day 2:** Issue #005 (security tests)
- **Day 3:** Issue #006 (integration tests)
- **Day 4:** Issue #007 (timeout), deploy to staging

### Recommended (1-2 weeks)
- **Week 1:** Phase 1 + 2 (security + testing)
- **Week 2:** Phase 3 (quality), deploy to production

### With Quality (2-3 weeks)
- **Week 1:** Phase 1 (security)
- **Week 2:** Phase 2 (testing) + deploy to staging
- **Week 3:** Phase 3 (refactoring) + production

---

## Risk Matrix

| Issue | Without Fix | With Fix | Impact |
|-------|-------------|----------|--------|
| #002 | System compromise | Safe | CRITICAL |
| #003 | Data breach | Safe | CRITICAL |
| #004 | Data corruption | Safe | HIGH |
| #005 | Undetected bugs | Caught early | HIGH |
| #006 | Unknown bugs | Confidence | MEDIUM |
| #007 | Bad UX | Good UX | LOW |
| #008 | Hard to maintain | Easy | LOW |

---

## Quick Start

### For Immediate Security Fixes:

```bash
# 1. Start with security
barf plan --issue=002
barf build --issue=002

barf plan --issue=003
barf build --issue=003

barf plan --issue=004
barf build --issue=004

# 2. Add security tests
barf plan --issue=005
barf build --issue=005

# 3. Verify all tests pass
bats tests/unit/*.bats

# 4. Deploy to staging
```

### For Production Readiness:

```bash
# 1. Complete Phase 1 (above)

# 2. Add integration tests
barf plan --issue=006
barf build --issue=006

# 3. Add timeout protection
barf plan --issue=007
barf build --issue=007

# 4. Run full test suite
bats tests/unit/*.bats tests/integration/*.bats

# 5. Deploy to production
```

---

## Related Documents

- **Security Audit:** `interview/out/17-production-code-audit.md`
- **Test Coverage:** `interview/out/18-test-coverage-analysis.md`
- **Executive Summary:** `interview/out/19-production-audit-executive-summary.md`

---

## Status Dashboard

Current state of issues:

```
📊 Progress: 12% (1/8 completed)

🔴 CRITICAL (4 issues)
  [ ] #002 - Command Injection
  [ ] #003 - Input Validation
  [ ] #004 - Race Condition
  [ ] #005 - Security Tests

🟠 HIGH (2 issues)
  [ ] #006 - Integration Tests
  [ ] #007 - Timeout Protection

🟡 MEDIUM (1 issue)
  [ ] #008 - Refactor run_loop

✅ COMPLETED (1 issue)
  [x] #001 - Phase 1.2 Dashboard
```

---

## Next Action

**Immediate:** Work on issue #002 (Command Injection)

```bash
barf plan --issue=002
```

**After #002-#005:** Deploy to staging and test
**After #006-#007:** Deploy to production

---

**Remember:** Do NOT deploy to production until Phase 1 (security) is complete!
