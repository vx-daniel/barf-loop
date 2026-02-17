# 29 - Split Output, Validation, and Auto-Continuation

> **Final location:** `docs/plans/29-split-output-validation-continuation.md`

## Context

When `barf build --batch=3` encounters a context overflow and splits an issue, three things break:

1. **No user-visible output** — The only message is "Split iteration completed - exiting". No info about how many sub-issues were created or their IDs.
2. **Parent state not set to SPLIT** — `PROMPT_split.md` tells Claude to create children and set `children=` metadata, but never instructs `state=SPLIT`. This means `auto_select_issue` could re-select the parent.
3. **Batch stops** — The split counts against the batch limit. Sub-issues sit as NEW until the user manually runs another batch. No automatic continuation.
4. **No validation** — `PROMPT_split.md` line 23 claims "Bash will validate sub-issues were created and retry" but no validation code exists.

## Changes

### 1. Fix `PROMPT_split.md` — add state=SPLIT instruction

**File:** `src/prompts/PROMPT_split.md`

Add to step 3 (parent metadata update):
```
- Set state=SPLIT
```

### 2. Add `issue_validate_split()` to `src/lib/issue.sh`

After `issue_increment_split_count()` (~line 394), add:

```bash
# Validate split produced children
# Args: $1=issue_id
# Returns: 0 if valid (children exist), 1 if not
# Outputs: child count to stdout
issue_validate_split() {
    local id="$1"
    issue_load "${id}"

    if [[ -z "${ISSUE_CHILDREN}" ]]; then
        return 1
    fi

    local count=0
    local missing=()
    IFS=',' read -ra children <<< "${ISSUE_CHILDREN}"
    for child in "${children[@]}"; do
        local child_path
        child_path=$(get_issue_path "${child}")
        if [[ -f "${child_path}" || -f "${child_path}.working" ]]; then
            count=$((count + 1))
        else
            missing+=("${child}")
        fi
    done

    if [[ ${#missing[@]} -gt 0 ]]; then
        return 1
    fi

    echo "${count}"
    return 0
}
```

### 3. Enhance `loop_run_split_iteration()` in `src/barf`

**File:** `src/barf:370-390`

After `run_claude_iteration` completes, add post-split validation, state transition, and summary output:

```bash
loop_run_split_iteration() {
    local issue_id="$1"
    local iteration="$2"

    local prompt_file="${PROMPTS_DIR}/PROMPT_split.md"
    local model="${SPLIT_MODEL:-sonnet}"
    local log_file=".logs/iteration_${issue_id}_${iteration}_split.json"

    info ""
    info "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    info "🔀 Running split iteration"
    info "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    info ""

    BARF_MODE="split"
    run_claude_iteration "${model}" "${prompt_file}" "${log_file}"

    # --- NEW: Validate + summarize ---

    # Ensure parent state is SPLIT (defensive — prompt should do this too)
    issue_load "${issue_id}"
    if [[ "${ISSUE_STATE}" != "SPLIT" ]]; then
        state_transition "${issue_id}" "SPLIT"
    fi

    # Validate children were created
    local child_count
    if child_count=$(issue_validate_split "${issue_id}"); then
        issue_load "${issue_id}"
        info ""
        info "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        info "✂️  Issue ${issue_id} split into ${child_count} sub-issues"
        info "   Children: ${ISSUE_CHILDREN}"
        info "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        info ""
    else
        warn "Split iteration completed but children not found"
        warn "Expected children in issue ${issue_id} metadata"
    fi

    return 0
}
```

### 4. Handle post-iteration split path in `run_loop()`

**File:** `src/barf` — inside `run_loop()`, around lines 614-617

The post-iteration overflow path switches `prompt_file` to split and continues to next iteration. After that split iteration runs, we need to validate and summarize. Add a `split_pending` flag:

```bash
# At top of run_loop(), add:
local split_pending=false

# At line 614-617, set the flag:
if [[ "${overflow_result}" == split:* ]]; then
    prompt_file="${PROMPTS_DIR}/PROMPT_split.md"
    model="${overflow_result#split:}"
    split_pending=true
fi

# After run_claude_iteration completes (line 581), before overflow checks, add:
if ${split_pending}; then
    split_pending=false
    # Validate split same as mid-iteration path
    issue_load "${ISSUE_ID}"
    if [[ "${ISSUE_STATE}" != "SPLIT" ]]; then
        state_transition "${ISSUE_ID}" "SPLIT"
    fi
    local child_count
    if child_count=$(issue_validate_split "${ISSUE_ID}"); then
        issue_load "${ISSUE_ID}"
        info ""
        info "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        info "✂️  Issue ${ISSUE_ID} split into ${child_count} sub-issues"
        info "   Children: ${ISSUE_CHILDREN}"
        info "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        info ""
    else
        warn "Split completed but children not found"
    fi
    break  # Exit inner loop, let batch loop handle continuation
fi
```

### 5. Batch continuation — don't count splits, auto-process sub-issues

**File:** `src/barf` — outer batch loop, after line 926

```bash
# After: issues_processed=$((issues_processed + 1))

# Check if issue was split — don't count against batch limit
issue_load "${ISSUE_ID}"
if [[ "${ISSUE_STATE}" == "SPLIT" ]]; then
    issues_processed=$((issues_processed - 1))
    info "Split doesn't count toward batch limit — continuing with sub-issues"
fi
```

This works because:
- `auto_select_issue("build")` already skips SPLIT parents (issue.sh:574)
- Sub-issues are created as NEW, which is in the build selection priority
- The batch loop naturally picks them up on next iteration

### 6. Tests

**File:** `tests/unit/issue.bats` — add split validation tests

```bash
@test "issue_validate_split returns child count when children exist" {
    create_test_issue "001" "SPLIT"
    # Add children metadata
    issue_update_metadata "001" "children" "001-1,001-2"
    # Create child files
    create_test_issue "001-1" "NEW"
    create_test_issue "001-2" "NEW"

    run issue_validate_split "001"
    [ "$status" -eq 0 ]
    [ "$output" = "2" ]
}

@test "issue_validate_split fails when no children metadata" {
    create_test_issue "001" "SPLIT"

    run issue_validate_split "001"
    [ "$status" -eq 1 ]
}

@test "issue_validate_split fails when child file missing" {
    create_test_issue "001" "SPLIT"
    issue_update_metadata "001" "children" "001-1,001-2"
    create_test_issue "001-1" "NEW"
    # 001-2 intentionally not created

    run issue_validate_split "001"
    [ "$status" -eq 1 ]
}
```

## Files Modified

| File | Change |
|------|--------|
| `src/prompts/PROMPT_split.md` | Add `state=SPLIT` instruction |
| `src/lib/issue.sh` | Add `issue_validate_split()` |
| `src/barf` | Enhance `loop_run_split_iteration()`, add `split_pending` flag in `run_loop()`, batch continuation logic |
| `tests/unit/issue.bats` | Add split validation tests |

## Verification

1. **Unit tests:** `bun run test -- tests/unit/issue.bats` — validates `issue_validate_split()`
2. **Full test suite:** `bun run test` — ensure no regressions
3. **Manual test:** Create an issue with large context, run `barf build --batch=3`, verify:
   - Split summary shows child count and IDs
   - Parent state transitions to SPLIT
   - Batch continues processing sub-issues without counting split against limit
