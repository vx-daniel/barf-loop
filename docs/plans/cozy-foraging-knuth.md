# Plan: Auto-plan split children in build mode

## Context

When `barf build --batch=N` runs and an issue overflows context, it triggers a split. The split prompt (`src/prompts/PROMPT_split.md`) creates child issues with `state=NEW` and no plan file. The batch then continues in build mode.

**The problem**: `auto_select_issue` in build mode uses priority `IN_PROGRESS → PLANNED → NEW`. Children are NEW, so they're deprioritized behind any existing PLANNED/IN_PROGRESS issues. In practice they're never reached during the same batch run. And if they were selected, building a NEW (unplanned) issue skips the planning step entirely.

**Observed**: In `platform-argus-mgmt`, `PH1-S2-DEVICE-LIST-PAGE-1` (a split child) was never picked up — 4 PLANNED issues and a stuck IN_PROGRESS issue always came first.

**Desired behavior**: After a split in build mode, immediately plan all NEW child issues before resuming the build batch.

## Root Cause

`src/barf` `main()` lines ~1001-1007: after SPLIT detection, the batch resets `ISSUE_ID=""` and loops back to `auto_select_issue`. Children (NEW, no plan) lose the race against higher-priority states.

## Fix

**File**: `src/barf`

**Where**: In the outer batch `while true` loop, inside the `if [[ "${ISSUE_STATE}" == "SPLIT" ]]` block (after `issues_processed` decrement, ~line 1003).

**Change**: After detecting a split in build mode, save `MODE`, switch to `"plan"`, call `run_loop` for each NEW child, then restore `MODE`.

```bash
if [[ "${ISSUE_STATE}" == "SPLIT" ]]; then
    issues_processed=$((issues_processed - 1))
    info "Split doesn't count toward batch limit — continuing with sub-issues"
    log_info "Split detected for ${ISSUE_ID} — not counting toward batch limit"

    # In build mode: auto-plan NEW children so they're ready to build
    if [[ "${MODE}" == "build" && -n "${ISSUE_CHILDREN}" ]]; then
        local _saved_mode="${MODE}"
        local _plan_model
        _plan_model=$(get_model_for_mode "plan")
        MODE="plan"
        info "Auto-planning split children before building..."

        local _child
        IFS=',' read -ra _child_ids <<< "${ISSUE_CHILDREN}"
        for _child in "${_child_ids[@]}"; do
            _child="${_child// /}"          # trim whitespace
            [[ -z "${_child}" ]] && continue

            issue_load "${_child}"
            if [[ "${ISSUE_STATE}" != "NEW" ]]; then
                log_info "Child ${_child} is ${ISSUE_STATE}, skipping plan"
                continue
            fi

            info "Planning child issue: ${_child}"
            log_info "Auto-planning child: ${_child}"
            ISSUE_ID="${_child}"
            run_loop "${_plan_model}"
        done

        MODE="${_saved_mode}"
        ISSUE_ID=""
    fi
fi
```

**Key details**:
- Planning children does NOT count toward the batch limit (only building does)
- Children already in PLANNED/IN_PROGRESS/COMPLETED state are skipped (idempotent)
- After the loop, `MODE` is restored to `"build"` and `ISSUE_ID=""` triggers normal `auto_select_issue` on the next iteration, which now finds PLANNED children
- `run_loop` reads `MODE` from the global, so setting it before the call is sufficient

## Critical Files

- `src/barf` — main() batch loop (~lines 999-1048)
- `src/lib/issue.sh` — `auto_select_issue`, `find_first_issue_by_state`, `issue_load`
- `src/prompts/PROMPT_split.md` — confirms children created with `state=NEW`
- `tests/unit/run_loop.bats` — existing loop tests (add new test here)

## Verification

1. Create a test issue, run `barf build`, trigger a split (or mock one by manually setting `state=SPLIT` + `children=` on a test issue)
2. Verify the batch automatically runs plan mode on each NEW child
3. Verify children reach `PLANNED` state before building begins
4. Run existing test suite: `bats tests/unit/run_loop.bats`
5. Check `.logs/barf.log` for `Auto-planning child:` entries after a split

## Out of scope

- The `barf stats` typo error in the other project's logs — that's a user-typed wrong command, unrelated
- BULLMQ stuck in IN_PROGRESS — separate issue, needs manual `barf build --issue=PH1-S3-BULLMQ-TELEMETRY-WORKER` to resume
