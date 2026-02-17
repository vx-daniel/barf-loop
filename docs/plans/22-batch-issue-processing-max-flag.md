# Implementation Plan: Batch Issue Processing with --batch Flag

**Issue:** Add `--batch=N` flag to process multiple issues sequentially
**Priority:** HIGH - Core workflow improvement
**Effort:** 1-2 hours
**Risk:** LOW - Additive change, no breaking changes to existing flags

## Problem Analysis

### Current Behavior
```bash
barf plan --max=10
# Runs: Issue 008 for up to 10 iterations (exits after 1 when plan detected)
# Result: Only issue 008 gets planned
```

**Gap:** No way to batch-process multiple issues automatically.

### Desired Behavior
```bash
barf plan --batch=10
# Should run: 008 → 009 → 010 → ... (up to 10 issues)
# Each issue gets one planning iteration, then moves to next NEW issue

barf plan --issue=008 --max=5
# Should run: Issue 008 for up to 5 iterations (UNCHANGED)
```

**Solution:** Add new `--batch=N` flag for issue count, keep `--max=N` for iterations per issue.

## Current Architecture

```
main() {
    auto_select_issue() → 008
    run_loop(008) {
        while iteration < max_iterations:
            run_claude_iteration(008)
            if plan_detected: break
    }
}
```

## Target Architecture

```
main() {
    for issues_processed in 0..max_iterations:
        issue_id = auto_select_issue()
        if no_issue_found: break
        run_loop_once(issue_id)
        if plan_not_created: break  # Failure case
}

run_loop_once(issue_id) {
    # Single iteration, no inner loop
    run_claude_iteration(issue_id)
}
```

## Key Design Decisions

### 1. Add `--batch` flag (NO BREAKING CHANGE)

**Design:** Add new `--batch=N` flag for batch processing, keep `--max=N` for iterations

**Rationale:**
- Additive change - no existing behavior broken
- Clear semantics: `--batch` = issue count, `--max` = iteration count
- Follows common CLI patterns (similar to xargs -n, parallel --jobs)

### 2. Single-iteration per issue in plan mode

**Design:** Each issue gets exactly ONE planning iteration in plan mode.

**Rationale:**
- Plan prompt says "When done, exit" (line 20 in PROMPT_plan.md)
- Planning is meant to be comprehensive in one pass
- If plan needs refinement, user can manually re-run with same issue

### 3. Fallback: No inner loop in plan mode

**Design:** Remove the `while true` loop from `run_loop()` for plan mode.

**Options:**
- **Option A:** Add mode check at top of `run_loop()` - if plan mode, run once and return
- **Option B:** Split into `run_loop()` and `run_single_iteration()`, call different function based on mode
- **Option C:** Use a flag like `single_iteration=true` passed to `run_loop()`

**Recommendation:** Option A (simplest) - Add early return for plan mode after single iteration.

## Implementation Plan

### Phase 1: Refactor run_loop() for single-iteration mode (30 min)

**File:** `src/barf` (lines 214-401)

**Changes:**

#### 1.1 Add single-iteration mode detection
```bash
run_loop() {
    local model="$1"
    local prompt_file="$PROMPTS_DIR/PROMPT_${MODE}.md"

    [[ -f "$prompt_file" ]] || die "$EXIT_GENERAL_ERROR" "Prompt file not found: $prompt_file"

    mkdir -p ".logs" "${PLAN_DIR:-plans}"

    if ! issue_is_locked "$ISSUE_ID"; then
        issue_lock "$ISSUE_ID"
    fi

    trap 'issue_unlock "$ISSUE_ID" 2>/dev/null || true' EXIT

    local iteration=0

    # Plan mode runs single iteration only
    local single_iteration=false
    if [[ "$MODE" == "plan" ]]; then
        single_iteration=true
    fi

    while true; do
        # ... existing iteration logic ...

        iteration=$((iteration + 1))

        # Exit after first iteration in single-iteration mode
        if $single_iteration; then
            info "Plan mode completed single iteration"
            break
        fi

        # ... rest of loop checks ...
    done

    # ... cleanup ...
}
```

**Testing:**
```bash
barf plan --issue=001 --max=1  # Should run 1 iteration only
barf build --issue=001 --max=5  # Should still run up to 5 iterations
```

---

### Phase 2: Add outer issue loop in main() (45 min)

**File:** `src/barf` (lines 476-571)

**Changes:**

#### 2.1 Add BATCH_COUNT variable to parse_args()

**Location:** Lines 38-113 in `src/barf`

Add after `MAX_ITERATIONS`:
```bash
ISSUE_ID=""
MAX_ITERATIONS=0
BATCH_COUNT=0  # NEW
MODEL_OVERRIDE=""
```

Add case in argument parser:
```bash
--batch=*)
    BATCH_COUNT="${1#*=}"
    shift
    ;;
```

#### 2.2 Modify main() to support batch processing

**Current code (lines 540-568):**
```bash
# Auto-select issue if not provided
if [[ -z "$ISSUE_ID" ]]; then
    ISSUE_ID=$(auto_select_issue "$MODE")
    info "Auto-selected issue: $ISSUE_ID"
fi

# Validate issue ID
validate_issue_id "$ISSUE_ID" || exit "$EXIT_INVALID_USAGE"

# ... determine model ...

# Run the main loop
run_loop "$model"
```

**New code:**
```bash
# Determine if batch mode (--batch set, no specific --issue)
local batch_mode=false
local issues_processed=0

if [[ -z "$ISSUE_ID" && $BATCH_COUNT -gt 0 ]]; then
    batch_mode=true
    info "Batch mode: processing up to $BATCH_COUNT issues"
fi

# Outer loop for batch processing
while true; do
    # Auto-select issue if not provided
    if [[ -z "$ISSUE_ID" ]]; then
        # Try to auto-select next issue
        if ! ISSUE_ID=$(auto_select_issue "$MODE" 2>/dev/null); then
            if $batch_mode && [[ $issues_processed -gt 0 ]]; then
                info "No more issues to process"
                break
            else
                error_issue_not_found "auto"
                exit "$EXIT_ISSUE_NOT_FOUND"
            fi
        fi
        info "Auto-selected issue: $ISSUE_ID"
    fi

    # Validate issue ID
    validate_issue_id "$ISSUE_ID" || exit "$EXIT_INVALID_USAGE"

    local issue_path
    issue_path=$(get_issue_path "$ISSUE_ID")
    if [[ ! -f "$issue_path" && ! -f "${issue_path}.working" ]]; then
        error_issue_not_found "$ISSUE_ID"
        exit "$EXIT_ISSUE_NOT_FOUND"
    fi

    # Determine model
    local model
    if [[ -n "$MODEL_OVERRIDE" ]]; then
        model="$MODEL_OVERRIDE"
    else
        model=$(get_model_for_mode "$MODE")
    fi

    log_info "Using model: $model"
    log_info "Issue ID: $ISSUE_ID"

    # Run the main loop for this issue
    run_loop "$model"

    issues_processed=$((issues_processed + 1))

    # Exit conditions for batch mode
    if ! $batch_mode; then
        # Single-issue mode: exit after one issue
        break
    fi

    if [[ $issues_processed -ge $BATCH_COUNT ]]; then
        info "Processed $issues_processed issues (batch limit: $BATCH_COUNT)"
        break
    fi

    # Check if issue was successfully processed
    issue_load "$ISSUE_ID"
    if [[ "$MODE" == "plan" && "$ISSUE_STATE" != "PLANNED" ]]; then
        warn "Issue $ISSUE_ID not marked as PLANNED - stopping batch"
        break
    fi

    # Reset ISSUE_ID for next auto-selection
    ISSUE_ID=""

    info ""
    info "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    info "Continuing to next issue..."
    info "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    info ""
done

info "Batch processing complete: $issues_processed issue(s) processed"
```

**Key logic:**
1. Detect batch mode: `--max` set AND no specific `--issue`
2. Loop: auto-select → validate → run_loop → increment counter
3. Exit when: max reached OR no more issues OR planning failed
4. Reset `ISSUE_ID=""` after each issue for re-selection

---

### Phase 3: No changes needed to run_loop() iteration handling

**Reason:** `--max` keeps its current meaning (iterations per issue), `--batch` is handled in outer loop only.

**Existing behavior preserved:**
- `barf plan --issue=008` → Single iteration (plan mode default)
- `barf build --issue=008 --max=5` → Up to 5 iterations per issue
- `barf plan --batch=10` → Processes 10 issues, each gets single iteration (plan mode default)

---

### Phase 4: Update help text and documentation (15 min)

**Files to update:**
1. `src/lib/output.sh` - `show_help()` function
2. `README.md` (if exists)
3. `AGENTS.md` - Usage examples

**Changes:**

#### 4.1 Update help text in output.sh

```bash
show_help() {
    cat <<EOF
Usage: barf <mode> [options]

Modes:
  init              Initialize barf in current directory
  plan              Plan implementation for issues
  build             Execute implementation
  status            Show current project status

Options:
  --issue=<id>      Specific issue ID (001, 002, etc.)
                    If omitted, auto-selects next issue

  --max=<n>         Maximum iterations per issue
                    Default: 0 (unlimited for build, 1 for plan)

  --batch=<n>       Process N issues sequentially (batch mode)
                    Only applies when --issue not specified
                    Default: 0 (single issue)

  --model=<name>    Override model (sonnet, opus, haiku)
  --format=<fmt>    Output format for status (markdown, json, text)
  -h, --help        Show this help
  -v, --version     Show version

Examples:
  # Plan single issue (auto-selected)
  barf plan

  # Plan specific issue
  barf plan --issue=008

  # Plan next 10 issues (batch mode)
  barf plan --batch=10

  # Build specific issue with iteration limit
  barf build --issue=008 --max=5

  # Batch process with custom model
  barf plan --batch=5 --model=opus

  # Show status as JSON
  barf status --format=json
EOF
}
```

#### 4.2 Update AGENTS.md

```markdown
# Build and Validation

## Running barf

# Plan single issue
barf plan

# Plan next 10 NEW issues in batch
barf plan --batch=10

# Build specific issue with retry limit
barf build --issue=008 --max=5
```

---

### Phase 5: Testing and Verification (30 min)

#### 5.1 Unit test scenarios

**Test cases:**
```bash
# Test 1: Single issue mode (no --batch)
barf plan --issue=001
# Expected: Plans issue 001, exits

# Test 2: Single issue with iteration limit (build mode)
barf build --issue=001 --max=3
# Expected: Runs issue 001 for up to 3 iterations

# Test 3: Batch mode with 1 issue available
barf plan --batch=10
# Setup: Only issue 008 in NEW state
# Expected: Plans issue 008, then "No more issues to process"

# Test 4: Batch mode with 3 issues available
barf plan --batch=10
# Setup: Issues 008, 009, 010 in NEW state
# Expected: Plans all 3, then "No more issues"

# Test 5: Batch mode with limit
barf plan --batch=2
# Setup: Issues 008, 009, 010 in NEW state
# Expected: Plans 008 and 009, then "Processed 2 issues (batch limit: 2)"

# Test 6: Explicit issue ignores batch
barf plan --issue=008 --batch=10
# Expected: Plans issue 008 only (--issue takes precedence)

# Test 7: Build mode should still allow iterations
barf build --issue=001 --max=5
# Expected: Runs issue 001 for up to 5 iterations (not batch mode)

# Test 8: Batch + max should work together
barf build --batch=3 --max=2
# Setup: Issues 001, 002, 003 in PLANNED state
# Expected: Runs each issue for up to 2 iterations, processes 3 issues total
```

#### 5.2 Integration tests

Create `tests/integration/batch_mode.bats`:
```bash
#!/usr/bin/env bats

load '../helpers/test_helper'

setup() {
    setup_test_env
    setup_test_barfrc

    # Create 3 NEW issues
    create_test_issue "001" "NEW"
    create_test_issue "002" "NEW"
    create_test_issue "003" "NEW"
}

@test "batch mode plans multiple issues" {
    # Mock Claude to create plan files
    export CLAUDE_MOCK=true

    run barf plan --batch=2

    [ "$status" -eq 0 ]
    [[ "$output" =~ "Processed 2 issues" ]]

    # Check that 2 issues were planned
    [ "$(issue_get_state "001")" = "PLANNED" ]
    [ "$(issue_get_state "002")" = "PLANNED" ]
    [ "$(issue_get_state "003")" = "NEW" ]  # Not processed
}

@test "batch mode stops when no more issues" {
    # Mock Claude
    export CLAUDE_MOCK=true

    run barf plan --batch=10

    [ "$status" -eq 0 ]
    [[ "$output" =~ "No more issues to process" ]]

    # All 3 should be planned
    [ "$(issue_get_state "001")" = "PLANNED" ]
    [ "$(issue_get_state "002")" = "PLANNED" ]
    [ "$(issue_get_state "003")" = "PLANNED" ]
}
```

#### 5.3 Manual verification

```bash
# Setup test issues
cd /tmp/test-barf
barf init
for i in {001..005}; do
    cp issues/TEMPLATE.md "issues/$i.md"
    sed -i "s/id=/id=$i/" "issues/$i.md"
    sed -i "s/title=/title=Test Issue $i/" "issues/$i.md"
done

# Test batch planning
time barf plan --batch=3

# Verify results
barf status
# Should show: 001=PLANNED, 002=PLANNED, 003=PLANNED, 004=NEW, 005=NEW

# Verify plan files created
ls -la plans/
# Should have: 001.md, 002.md, 003.md
```

---

## Success Criteria

- [ ] `barf plan --batch=10` processes up to 10 NEW issues sequentially
- [ ] Each issue gets one planning iteration in plan mode
- [ ] `barf plan --issue=008` plans only issue 008 (explicit issue)
- [ ] `barf build --issue=001 --max=5` still allows up to 5 iterations (UNCHANGED)
- [ ] `--issue` flag takes precedence over `--batch` flag
- [ ] Batch mode exits gracefully when no more issues available
- [ ] Help text clearly documents new `--batch` flag
- [ ] All existing tests pass
- [ ] New integration tests for batch mode pass

---

## Files to Modify

1. **`src/barf`** (lines 38-113, 214-571)
   - Add `BATCH_COUNT` variable and `--batch=N` argument parsing
   - Modify `run_loop()` to support single-iteration mode (plan mode)
   - Add outer loop in `main()` for batch processing

2. **`src/lib/output.sh`**
   - Update `show_help()` with new `--batch` flag documentation

3. **`AGENTS.md`**
   - Update usage examples for batch mode

4. **`tests/integration/batch_mode.bats`** (NEW)
   - Integration tests for batch processing

---

## Risks and Mitigation

### Risk 1: Flag interaction complexity

**Impact:** Users might be confused by `--batch` and `--max` interaction

**Mitigation:**
- Clear documentation in help text
- `--issue` takes precedence over `--batch` (explicit > implicit)
- Error message if conflicting flags used inappropriately

### Risk 2: Incomplete planning detection

**Impact:** Batch mode might continue to next issue even if planning failed

**Mitigation:**
- Check `ISSUE_STATE == "PLANNED"` after each issue
- Break loop if state transition didn't happen
- Log warning when planning appears incomplete

### Risk 3: Resource exhaustion

**Impact:** `barf plan --batch=1000` could run for hours

**Mitigation:**
- Already limited by available NEW issues
- User controls --batch value
- Consider adding timeout per issue (future enhancement)

---

## Alternative Designs Considered

### Alternative A: Repurpose --max flag

**Design:** Change `--max` semantics based on mode
```bash
barf plan --max=10        # Plan 10 issues (mode-specific)
barf build --max=5        # 5 iterations per issue
```

**Pros:** Single flag, fewer options
**Cons:** Breaking change, mode-dependent behavior

**Verdict:** Rejected - User said "don't rename max"

### Alternative B: Use different flag syntax

**Design:** Use `--max-issues` and `--max-iterations`
```bash
barf plan --max-issues=10
barf build --issue=008 --max-iterations=5
```

**Pros:** Crystal clear semantics
**Cons:** Verbose, more typing

**Verdict:** Rejected - Too verbose

### Alternative C: Add --batch flag (SELECTED)

**Design:** Keep `--max` for iterations, add new `--batch` for issue count
```bash
barf plan --batch=10        # Plan 10 issues
barf build --issue=008 --max=5  # 5 iterations on issue 008
```

**Pros:** No breaking change, explicit flags, clear semantics
**Cons:** Two similar flags (minor)

**Verdict:** **SELECTED** - Additive, no breaking changes

---

## Implementation Timeline

- **Phase 1:** 30 minutes - Refactor run_loop() for single-iteration mode
- **Phase 2:** 45 minutes - Add outer issue loop in main()
- **Phase 3:** 15 minutes - Update iteration limit handling
- **Phase 4:** 15 minutes - Update help and docs
- **Phase 5:** 30 minutes - Testing and verification

**Total: ~2 hours**

---

## Verification Commands

```bash
# Verify batch planning
barf plan --batch=5

# Check planned issues
barf status

# Verify plan files exist
ls -la plans/

# Verify each plan is complete
for f in plans/*.md; do
    echo "=== $f ==="
    head -20 "$f"
done

# Test build mode unchanged (--max still works)
barf build --issue=001 --max=3

# Test batch + max combination
barf build --batch=2 --max=3
```
