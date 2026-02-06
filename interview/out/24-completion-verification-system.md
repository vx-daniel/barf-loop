# Plan: Ensure Work Completion with Verification

## Problem

Issue 010 ran 2 instances because status wasn't updated. Root cause:

1. **PROMPT_build.md:24** says "Bash will handle state updates"
2. **Reality**: Bash only CHECKS state (`src/barf:526-530`), doesn't UPDATE it
3. **Result**: Claude doesn't update state → loop runs multiple times

## Solution: Hybrid Verification (3 layers)

1. **Fix prompt** - Tell Claude to explicitly update state to COMPLETED
2. **Add checkbox verification** - Parse acceptance criteria, auto-complete if all checked
3. **Integrate tests** - If TEST_COMMAND configured, require tests pass too

## Files to Modify

### 1. `src/prompts/PROMPT_build.md`

Change line 24 from:
```
When done, exit. Bash will handle dashboard, context monitoring, and state updates.
```

To:
```
When ALL acceptance criteria are met:
1. Check all `- [ ]` boxes in issue file (change to `- [x]`)
2. Update `state=IN_PROGRESS` to `state=COMPLETED` in issue frontmatter
3. Then exit.

Bash handles dashboard and context monitoring only.
```

### 2. `src/lib/issue.sh` - Add verification function

```bash
# Check if all acceptance criteria checkboxes are checked
# Args: $1=issue_id
# Returns: 0 if all checked (or no checkboxes), 1 if unchecked exist
issue_check_acceptance_criteria() {
    local id="$1"
    local path
    path=$(get_issue_path "$id")
    [[ -f "${path}.working" ]] && path="${path}.working"

    local content
    content=$(issue_get_content "$path")

    local in_criteria=false
    local unchecked=0 checked=0

    while IFS= read -r line; do
        if [[ "$line" =~ ^##[[:space:]]*Acceptance[[:space:]]*Criteria ]]; then
            in_criteria=true; continue
        fi
        $in_criteria && [[ "$line" =~ ^## ]] && break

        if $in_criteria; then
            [[ "$line" =~ ^[[:space:]]*-[[:space:]]*\[[[:space:]]\] ]] && ((unchecked++))
            [[ "$line" =~ ^[[:space:]]*-[[:space:]]*\[[xX]\] ]] && ((checked++))
        fi
    done <<< "$content"

    # No checkboxes = can't verify, allow
    [[ $((checked + unchecked)) -eq 0 ]] && return 0

    # All checked?
    [[ $unchecked -eq 0 ]]
}
```

### 3. `src/barf` - Add completion verification

Add after `loop_run_validation()` (~line 420):

```bash
# Verify issue completion based on acceptance criteria
# Args: $1=issue_id, $2=iteration
# Returns: 0 if verified complete, 1 if not
loop_verify_completion() {
    local issue_id="$1"
    local iteration="$2"

    issue_load "$issue_id"
    [[ "$ISSUE_STATE" == "COMPLETED" ]] && return 0

    # Check acceptance criteria
    if ! issue_check_acceptance_criteria "$issue_id"; then
        log_info "Acceptance criteria not met - continuing"
        return 1
    fi

    # Check tests (if configured)
    if [[ -n "${TEST_COMMAND:-}" ]]; then
        if ! bash -c "$TEST_COMMAND" > ".logs/verify_${iteration}.log" 2>&1; then
            log_warn "Verification tests failed - continuing"
            return 1
        fi
    fi

    # All checks passed
    info "All acceptance criteria met - marking COMPLETED"
    issue_set_state "$issue_id" "COMPLETED"
    return 0
}
```

Integrate into main loop (~line 533):

```bash
        # Run validation if configured
        loop_run_validation "$iteration"

        # Verify completion based on acceptance criteria
        if loop_verify_completion "$ISSUE_ID" "$iteration"; then
            info "Issue verified complete"
            break
        fi
```

### 4. `tests/unit/completion.bats` - New test file

Test cases:
- All boxes checked → returns 0
- Unchecked boxes → returns 1
- No checkboxes → returns 0 (can't verify, allow)
- Uppercase [X] handled
- `loop_verify_completion` marks state COMPLETED

## Verification

```bash
# Run unit tests
bats tests/unit/completion.bats

# Integration test
# 1. Create test issue with unchecked criteria
# 2. Run barf build
# 3. Verify loop continues until criteria met
# 4. Check state is COMPLETED when done

# Manual test
barf build --issue=010  # Should only run once now
```

## Summary

| Layer | What | Where |
|-------|------|-------|
| Prompt fix | Tell Claude to update state | PROMPT_build.md |
| Checkbox verification | Auto-complete if criteria met | issue.sh + barf |
| Test integration | Require tests pass | loop_verify_completion |

Defense in depth: Even if Claude forgets, bash verifies and updates state.
