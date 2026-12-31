# Test Coverage Analysis: barf-loop

**Date:** 2026-02-05
**Total Tests:** 281
**Overall Function Coverage:** 71% (50/70 functions)
**Assessment:** Good unit coverage, critical gaps in integration testing

---

## Executive Summary

The barf-loop codebase has **excellent unit test coverage** for library functions (71% overall), with some modules at 100% coverage. However, there are **critical gaps** in testing the main CLI logic and integration workflows.

**Strengths:**
- ✅ 281 comprehensive unit tests
- ✅ Excellent coverage of core libraries (issue.sh, dashboard.sh, errors.sh)
- ✅ Good edge case handling for configuration and state management
- ✅ Uses industry-standard Bats framework

**Critical Gaps:**
- ❌ 0% coverage of main CLI (src/barf) - 547 lines untested
- ❌ Security-critical paths untested (TEST_COMMAND execution)
- ❌ Missing end-to-end integration tests
- ❌ No coverage measurement tooling

**Grade:** B+ (Good, but needs critical path testing before production)

---

## Coverage by Module

### Excellent Coverage (90-100%)

#### dashboard.sh: 100% (8/8 functions)
✅ All functions tested:
- `render_progress_bar()` - Progress bar rendering
- `count_issues_by_state()` - Issue counting
- `count_total_issues()` - Total count
- `calculate_progress()` - Progress calculation
- `generate_progress_md()` - Markdown generation
- `show_status_markdown()` - Markdown output
- `show_status_text()` - Text output
- `show_status_json()` - JSON output

**Assessment:** Comprehensive testing of all output formats.

#### errors.sh: 100% (4/4 functions)
✅ All functions tested:
- `die()` - Fatal error handling
- `error_issue_not_found()` - Issue not found errors
- `error_invalid_mode()` - Invalid mode errors
- `error_missing_dependency()` - Dependency errors

**Assessment:** Complete error handling coverage.

#### issue.sh: 94% (17/18 functions)
✅ Well-tested functions:
- `issue_parse_frontmatter()` - Frontmatter parsing
- `issue_get_content()` - Content extraction
- `issue_exists()` - Existence check
- `issue_get_state()` - State retrieval
- `issue_get_split_count()` - Split counting
- `issue_increment_split_count()` - Split increment
- `issue_set_state()` - State mutation
- `issue_update_metadata()` - Metadata updates
- `state_can_transition()` - Transition validation
- `state_transition()` - State transitions
- `auto_select_issue()` - Auto-selection logic
- `issue_lock()` - File locking
- `issue_unlock()` - File unlocking
- `issue_is_locked()` - Lock checking
- `issue_is_complete()` - Completion check
- `issue_mark_stuck()` - Stuck marking
- `issue_load()` - Issue loading

❌ Untested:
- `find_first_issue_by_state()` - Internal helper (low risk)

**Assessment:** Excellent coverage of state machine and file operations.

#### context.sh: 90% (9/10 functions)
✅ Well-tested functions:
- `context_parse_usage()` - Usage parsing
- `context_monitor_stream()` - Stream monitoring
- `context_display_update()` - Display updates
- `context_display_clear()` - Display clearing
- `context_check_overflow()` - Overflow detection
- `context_should_split()` - Split decision
- `context_handle_overflow()` - Overflow handling
- `context_get_usage_percent()` - Percentage calculation
- `context_status_line()` - Status formatting

❌ Untested:
- `_context_spinner_loop()` - Internal spinner (low risk)

**Assessment:** Strong coverage of critical context management.

#### core.sh: 85% (6/7 functions)
✅ Well-tested functions:
- `check_bash_version()` - Version checking
- `require_command()` - Command validation
- `check_dependencies()` - Dependency checking
- `substitute_prompt_vars()` - Variable substitution
- `validate_issue_id()` - ID validation
- `get_issue_path()` - Path construction

❌ Untested:
- `get_script_dir()` - Script directory resolution (low risk)

**Assessment:** Good coverage of validation and utility functions.

---

### Fair Coverage (50-80%)

#### config.sh: 66% (4/6 functions)
✅ Tested:
- `validate_config()` - Config validation
- `load_config()` - Config loading
- `get_model_for_mode()` - Model selection
- `get_context_threshold()` - Threshold calculation

❌ Untested:
- `set_defaults()` - Default value assignment
- `get_model_context_limit()` - Model limits

**Risks:**
- Default values not validated
- Model limits not tested (could cause overflow miscalculation)

**Recommendation:** Add tests for default configuration values.

#### agents.sh: 50% (1/2 functions)
✅ Tested:
- `agents_ensure_exists()` - File creation

❌ Untested:
- `agents_update_section()` - Section updates (has TODO comment)

**Risks:**
- Section update logic not implemented or tested

**Recommendation:** Either implement or remove TODO.

---

### Poor Coverage (0-40%)

#### log.sh: 33% (1/3 functions)
✅ Tested:
- `log()` - Main logging function

❌ Untested:
- `log_debug()` - Debug logging wrapper
- `log_error()` - Error logging wrapper

**Risks:**
- Low risk (simple wrappers)
- May miss log level handling bugs

**Recommendation:** Add basic tests for log level filtering.

---

### Zero Coverage (Critical!)

#### src/barf (main CLI): 0% (0/7 functions)
❌ **CRITICAL:** All functions untested:
- `resolve_script_dir()` - Script path resolution
- `parse_args()` - **SECURITY RISK:** Argument parsing
- `check_incomplete_work()` - Crash recovery
- `run_claude_iteration()` - **CRITICAL:** Claude execution
- `run_loop()` - **CRITICAL:** Main workflow loop
- `init_project()` - Project initialization
- `main()` - Entry point

**Risks:**
- **HIGH:** Command injection (TEST_COMMAND via eval)
- **HIGH:** Argument parsing vulnerabilities
- **HIGH:** Core workflow untested
- **MEDIUM:** Crash recovery untested

**Impact:** 547 lines of critical code with 0% coverage!

**Recommendation:**
1. Add integration tests for main workflow
2. Add security tests for argument parsing
3. Mock Claude CLI for iteration testing

#### output.sh: 0% (0/10 functions)
❌ All functions untested:
- `show_version()`, `show_help()`, `show_command_help()`
- `iteration_header()`, `completion_summary()`
- `spinner()`, `spinner_done()`, `spinner_fail()`
- `warn()`, `info()`

**Risks:**
- Low (UI/display only, no state changes)

**Recommendation:** Low priority, manual testing sufficient.

#### spinner.sh: 0% (0/2 functions)
❌ Untested:
- `set_spinner()`, `start()`

**Risks:**
- Low (visual feedback only)

#### progress_advanced.sh: 0% (0/1 function)
❌ Untested:
- `start()` - Advanced progress display

**Risks:**
- Low (appears unused, candidate for removal)

---

## Critical Path Analysis

### 🔴 HIGH RISK: Untested Critical Paths

#### 1. run_claude_iteration() [src/barf:156-211]
**Function:** Executes Claude CLI, handles context overflow detection

**Current Coverage:** 0%

**Missing Tests:**
- Claude process execution and error handling
- Context overflow detection mid-stream
- PID file creation and cleanup
- Trap cleanup on interruption
- Stream JSON parsing
- Timeout handling (currently missing)

**Why Critical:**
- Core functionality of entire system
- Handles external process execution
- Complex error scenarios
- Stream processing with real-time monitoring

**Test Strategy:**
```bash
@test "run_claude_iteration executes Claude successfully" {
    # Mock Claude CLI
    function claude() { echo '{"type":"message_start"}'; }
    export -f claude

    run_claude_iteration "sonnet" "prompt.md" "output.log"
    [ "$status" -eq 0 ]
    [ -f "output.log" ]
}

@test "run_claude_iteration detects context overflow" {
    # Mock Claude with overflow JSON
    function claude() {
        echo '{"message":{"usage":{"input_tokens":150000}}}'
    }
    export -f claude

    run_claude_iteration "sonnet" "prompt.md" "output.log"
    [ "$status" -eq 1 ]  # Overflow detected
}

@test "run_claude_iteration handles Claude failure" {
    function claude() { return 1; }
    export -f claude

    run_claude_iteration "sonnet" "prompt.md" "output.log"
    [ "$status" -eq 2 ]  # Error
}
```

#### 2. run_loop() [src/barf:213-401]
**Function:** Main iteration loop, state management, validation

**Current Coverage:** 0%

**Missing Tests:**
- Iteration limit enforcement (MAX_ITERATIONS)
- State transitions (NEW→IN_PROGRESS, etc.)
- Plan file detection and state change
- Context overflow handling
- Test command execution (**SECURITY CRITICAL**)
- Issue locking/unlocking
- Dashboard generation

**Why Critical:**
- 188 lines of complex logic
- Controls entire workflow
- Multiple responsibilities (god function)
- State management across iterations

**Test Strategy:**
```bash
@test "run_loop respects MAX_ITERATIONS" {
    MAX_ITERATIONS=2
    create_test_issue "001" "NEW"

    # Mock run_claude_iteration to succeed immediately
    function run_claude_iteration() { return 0; }
    export -f run_claude_iteration

    run_loop "sonnet"

    # Check only 2 iterations ran
    [ $(ls .logs/iteration_001_*.json | wc -l) -eq 2 ]
}

@test "run_loop transitions NEW to IN_PROGRESS on build" {
    MODE="build"
    create_test_issue "001" "NEW"

    run_loop "sonnet"

    state=$(issue_get_state "001")
    [ "$state" = "IN_PROGRESS" ]
}

@test "run_loop detects plan file and marks PLANNED" {
    MODE="plan"
    create_test_issue "001" "NEW"

    # Create plan file during mock iteration
    function run_claude_iteration() {
        echo "# Plan" > "plans/001.md"
        return 0
    }
    export -f run_claude_iteration

    run_loop "opus"

    state=$(issue_get_state "001")
    [ "$state" = "PLANNED" ]
}
```

#### 3. parse_args() [src/barf:44-114]
**Function:** Command-line argument parsing

**Current Coverage:** 0%

**Missing Tests:**
- Valid mode parsing
- Invalid mode handling
- Flag parsing (--issue=, --max=, --model=)
- Help/version flags
- Malformed arguments
- Security: injection attempts

**Why Critical:**
- Input validation entry point
- Security boundary
- User-facing interface

**Test Strategy:**
```bash
@test "parse_args accepts valid mode" {
    parse_args plan --issue=001
    [ "$MODE" = "plan" ]
    [ "$ISSUE_ID" = "001" ]
}

@test "parse_args rejects invalid mode" {
    run parse_args hacker --issue=001
    [ "$status" -ne 0 ]
    [[ "$output" =~ "Invalid mode" ]]
}

@test "parse_args handles shell metacharacters safely" {
    run parse_args plan --issue='\$(rm -rf /)'
    [ "$status" -ne 0 ]
}
```

#### 4. TEST_COMMAND Execution [src/barf:381]
**Function:** Executes user-defined test command

**Current Coverage:** 0%

**Security Risk:** 🔴 **CRITICAL - Command Injection**

**Current Code:**
```bash
if eval "$TEST_COMMAND" > ".logs/test_${iteration}.log" 2>&1; then
```

**Missing Tests:**
- Malicious command detection
- Command validation
- Eval injection scenarios
- Output capturing
- Error handling

**Test Strategy:**
```bash
@test "TEST_COMMAND rejects malicious input" {
    TEST_COMMAND='echo hacked && rm -rf /'

    run run_loop "sonnet"
    [ "$status" -ne 0 ]
    [[ "$output" =~ "Invalid test command" ]]
    [ ! -f "/.hacked" ]  # Verify command didn't execute
}

@test "TEST_COMMAND allows whitelisted commands" {
    TEST_COMMAND='bats tests/unit/*.bats'

    # Should succeed or fail based on tests, not be rejected
    run_loop "sonnet"
    # Not: [ "$status" -eq EXIT_INVALID_USAGE ]
}
```

---

### 🟡 MEDIUM RISK: Partially Tested

#### 5. config.sh: set_defaults()
**Coverage:** 0%
**Risk:** Environment variable handling untested

**Missing Tests:**
- Default value assignment
- Environment variable override (`${VAR:-default}`)
- Invalid environment values

#### 6. config.sh: get_model_context_limit()
**Coverage:** 0%
**Risk:** Context calculations may be incorrect

**Missing Tests:**
- Model-specific limits (opus: 200K, sonnet: 200K, haiku: 200K)
- Invalid model handling
- Default fallback

---

## Edge Case Coverage

### ✅ Well-Tested Edge Cases

**Issue Management:**
- ✅ Empty issue directories
- ✅ Missing frontmatter fields
- ✅ Circular dependencies in split issues
- ✅ Invalid state transitions
- ✅ Concurrent locking attempts
- ✅ Issue already locked
- ✅ COMPLETE vs COMPLETED normalization (newly added)

**Context Management:**
- ✅ Context overflow detection
- ✅ Max splits reached
- ✅ Partial JSON parsing
- ✅ Missing usage data
- ✅ Real-time overflow interruption

**Configuration:**
- ✅ Invalid CONTEXT_USAGE_PERCENT (not numeric, out of range)
- ✅ Invalid MAX_AUTO_SPLITS (not numeric)
- ✅ Trailing slashes in paths
- ✅ Missing .barfrc file

### ❌ Missing Edge Cases

**Security (CRITICAL):**
- ❌ Malicious TEST_COMMAND with shell metacharacters
- ❌ Shell injection in issue IDs (e.g., `$(rm -rf /)`)
- ❌ Path traversal in ISSUE_ID (e.g., `../../../etc/passwd`)
- ❌ Command injection via MODEL_OVERRIDE
- ❌ Symlink attacks on issue files

**Concurrency:**
- ❌ Race condition in file creation (issue locking)
- ❌ Multiple barf instances on same issue
- ❌ Interrupted file operations (partial writes)
- ❌ Lock file cleanup after crash

**Resource Exhaustion:**
- ❌ Very long issue IDs (>1000 chars)
- ❌ Huge log files (>100MB)
- ❌ Disk full scenarios
- ❌ Too many split iterations (>MAX_AUTO_SPLITS)
- ❌ Context usage >100%

**Error Recovery:**
- ❌ Corrupted issue files (invalid frontmatter)
- ❌ Partial writes from crashes (truncated YAML)
- ❌ Stale lock files (.working files left behind)
- ❌ Missing dependencies mid-execution

**Integration Workflows:**
- ❌ Complete plan→build→complete workflow
- ❌ Context overflow triggering split mid-build
- ❌ Git operations during build (commit failures)
- ❌ Multiple issues in dependency chain
- ❌ Split issue completion rolling up to parent

---

## Test Quality Assessment

### ✅ Strengths

1. **Comprehensive Unit Tests**
   - 281 tests covering 70+ functions
   - Good use of test helpers and fixtures
   - Clear test naming conventions

2. **Good Edge Case Handling**
   - Tests invalid inputs systematically
   - Covers configuration edge cases well
   - Tests state machine transitions thoroughly

3. **Proper Test Structure**
   - Uses Bats framework (industry standard)
   - Clear setup/teardown
   - Isolated test environments

4. **Integration Tests Exist**
   - `tests/integration/workflow.bats` - Basic workflow tests
   - `tests/integration/install.bats` - Installation tests

### ⚠️ Weaknesses

1. **Missing Critical Path Tests**
   - Main CLI logic (run_loop, run_claude_iteration) untested
   - Security-critical paths (TEST_COMMAND) untested

2. **No Coverage Measurement**
   - No kcov or similar tool
   - Can't track coverage over time
   - Don't know actual line coverage (only function coverage)

3. **Limited Integration Tests**
   - Only 2 integration test files
   - Don't test end-to-end workflows thoroughly
   - Missing multi-issue dependency scenarios

4. **No Security Tests**
   - Command injection not tested
   - Path traversal not tested
   - Input validation edge cases missing

5. **No Performance Tests**
   - No tests for large issue sets
   - No tests for long-running operations
   - No timeout/cancellation tests

---

## Recommendations

### Priority 1: Critical (Fix Before Production)

1. **Add Security Tests**
   ```bash
   # tests/unit/security.bats
   @test "rejects malicious TEST_COMMAND"
   @test "rejects path traversal in ISSUE_ID"
   @test "sanitizes shell metacharacters"
   ```

2. **Add Main CLI Tests**
   ```bash
   # tests/unit/cli.bats (expand existing)
   @test "run_loop respects iteration limit"
   @test "run_loop handles context overflow"
   @test "parse_args validates input"
   ```

3. **Add Integration Tests**
   ```bash
   # tests/integration/workflow.bats (expand)
   @test "complete workflow: plan → build → complete"
   @test "context overflow triggers split"
   @test "split issue completes and rolls up"
   ```

### Priority 2: High (Improve Confidence)

4. **Add Coverage Measurement**
   - Install `kcov` for bash coverage
   - Add to CI pipeline
   - Set target: 80% line coverage

5. **Test Untested Functions**
   - `set_defaults()` - config.sh
   - `get_model_context_limit()` - config.sh
   - `agents_update_section()` - agents.sh

6. **Add Concurrency Tests**
   ```bash
   @test "multiple barf instances handle locking correctly"
   @test "interrupted operations clean up properly"
   ```

### Priority 3: Medium (Quality of Life)

7. **Add Performance Tests**
   - Large issue sets (100+ issues)
   - Long-running operations
   - Memory usage

8. **Add Error Recovery Tests**
   - Corrupted files
   - Stale locks
   - Missing dependencies

9. **Improve Test Helpers**
   - Add security test helpers
   - Add workflow test helpers
   - Centralize mocking

### Priority 4: Low (Nice to Have)

10. **Test UI Functions**
    - output.sh functions (low risk)
    - spinner.sh functions (low risk)

11. **Add Fuzz Testing**
    - Random input generation
    - Property-based testing

---

## Implementation Plan

### Phase 1: Security Tests (2-3 hours)

**File:** `tests/unit/security.bats` (new)

```bash
#!/usr/bin/env bats

@test "TEST_COMMAND rejects rm -rf" {
    TEST_COMMAND='rm -rf /'
    run validate_test_command "$TEST_COMMAND"
    [ "$status" -ne 0 ]
}

@test "ISSUE_ID rejects path traversal" {
    run validate_issue_id '../../../etc/passwd'
    [ "$status" -ne 0 ]
    [[ "$output" =~ "cannot contain" ]]
}

@test "ISSUE_ID rejects shell metacharacters" {
    run validate_issue_id '$(rm -rf /)'
    [ "$status" -ne 0 ]
}

@test "ISSUE_ID accepts valid IDs" {
    run validate_issue_id '001'
    [ "$status" -eq 0 ]

    run validate_issue_id '005-2'
    [ "$status" -eq 0 ]
}
```

### Phase 2: CLI Integration Tests (4-5 hours)

**File:** `tests/integration/workflow.bats` (expand)

```bash
@test "plan mode creates plan file and sets PLANNED state" {
    create_test_issue "001" "NEW"

    # Mock Claude to create plan
    export MOCK_CLAUDE=1

    barf plan --issue=001 --max=1

    [ -f "plans/001.md" ]
    state=$(issue_get_state "001")
    [ "$state" = "PLANNED" ]
}

@test "build mode transitions PLANNED to IN_PROGRESS" {
    create_test_issue "001" "PLANNED"
    create_plan "001"

    barf build --issue=001 --max=1

    state=$(issue_get_state "001")
    [ "$state" = "IN_PROGRESS" ]
}

@test "complete workflow: NEW → PLANNED → IN_PROGRESS → COMPLETED" {
    create_test_issue "001" "NEW"

    # Plan
    barf plan --issue=001 --max=1
    [ "$(issue_get_state '001')" = "PLANNED" ]

    # Build (simulate completion)
    barf build --issue=001 --max=1
    # Manually mark complete for now (until auto-completion implemented)
    issue_set_state "001" "COMPLETED"

    [ "$(issue_get_state '001')" = "COMPLETED" ]
}
```

### Phase 3: Coverage Measurement (1-2 hours)

```bash
# Install kcov
sudo apt-get install kcov  # or equivalent

# Run tests with coverage
kcov --exclude-path=tests coverage/ bats tests/unit/*.bats

# View coverage report
firefox coverage/index.html
```

**Add to CI:**
```yaml
# .github/workflows/test.yml
- name: Run tests with coverage
  run: |
    kcov coverage/ bats tests/unit/*.bats
    kcov coverage/ bats tests/integration/*.bats

- name: Upload coverage
  run: bash <(curl -s https://codecov.io/bash)
```

---

## Coverage Metrics

### Current State

| Metric | Value | Target | Status |
|--------|-------|--------|--------|
| Total Tests | 281 | - | ✅ Good |
| Function Coverage | 71% | 80% | ⚠️ Close |
| Main CLI Coverage | 0% | 60% | ❌ Critical |
| Line Coverage | Unknown | 80% | ❌ Unknown |
| Security Tests | 0 | 10+ | ❌ Missing |
| Integration Tests | ~15 | 30+ | ⚠️ Fair |

### Target State (Production Ready)

| Metric | Target | Priority |
|--------|--------|----------|
| Function Coverage | 85% | High |
| Line Coverage | 80% | High |
| Main CLI Coverage | 70% | Critical |
| Security Tests | 15+ | Critical |
| Integration Tests | 40+ | High |
| Coverage Tracking | Yes | Medium |

---

## Conclusion

The barf-loop test suite demonstrates **excellent unit test coverage** for library functions (71% function coverage, 281 tests). The state machine, configuration, and dashboard modules are particularly well-tested.

**However**, there are **critical gaps**:
1. ❌ Main CLI logic (547 lines) has **0% coverage**
2. ❌ Security-critical paths (TEST_COMMAND, ISSUE_ID) **not tested**
3. ❌ Missing end-to-end integration tests

**Recommendation:**
- **DO NOT deploy to production** until Phase 1 & 2 security/integration tests complete
- Current grade: **B+** (Good libraries, critical gaps)
- With security tests: **A-** (Production ready)
- Estimated effort: **8-10 hours** for production readiness

**Next Steps:**
1. Fix command injection vulnerability (see audit report #17)
2. Add security tests (Phase 1)
3. Add CLI integration tests (Phase 2)
4. Measure line coverage with kcov (Phase 3)
5. Track coverage in CI/CD

---

## Files Referenced

- Source: `src/barf`, `src/lib/*.sh`
- Tests: `tests/unit/*.bats`, `tests/integration/*.bats`
- Related: `interview/out/17-production-code-audit.md` (security findings)
