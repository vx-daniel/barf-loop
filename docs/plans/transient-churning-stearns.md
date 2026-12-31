# Plan: Fix Empty ISSUE_ID After loop_plan_split_children

**Plan file:** `docs/plans/30-fix-empty-issue-id-after-split-children.md`

## Context

When barf processes a SPLIT issue in build mode, it calls `loop_plan_split_children()` to auto-plan
any NEW child issues. After that function returns, the outer loop (in the `barf` main body) calls
`issue_load "${ISSUE_ID}"` to check state and continue batch processing. However, `ISSUE_ID` is
empty at that point, causing:

```
ERROR: Issue  not found at planning/phase-1/.md
```

The issue ID is blank, the path has no filename. The error comes from `issue_load()` →
`get_issue_path("")` → `${ISSUES_DIR}/.md`.

## Root Cause

**File:** `src/barf`, lines 577–606

`loop_plan_split_children()` correctly saves and restores `MODE` (it temporarily overrides it to
`"plan"`), but applies the same mutation to `ISSUE_ID` without saving and restoring it:

```bash
loop_plan_split_children() {
    local children_csv="$1"
    local _saved_mode="${MODE}"          # ✓ MODE is saved
    # MISSING: local _saved_issue_id="${ISSUE_ID}"
    ...
    for _child in "${_child_ids[@]}"; do
        ...
        ISSUE_ID="${_child}"             # Mutates ISSUE_ID to child
        run_loop "${_plan_model}"
    done

    MODE="${_saved_mode}"                # ✓ MODE is restored
    ISSUE_ID=""                          # ✗ ISSUE_ID is cleared, not restored!
}
```

After the function returns, the caller at line 1074 calls `issue_load "${ISSUE_ID}"` with an empty
string.

The comment at line 575 even documents this incorrectly as intentional:
```
#   - Resets ISSUE_ID="" after the loop
```

## Call Stack

```
main batch loop (src/barf ~line 1043)
  └── run_loop()           → processes parent issue in build mode
  └── issue_load()         → line 1048, confirms ISSUE_STATE == "SPLIT"
  └── loop_plan_split_children()  → line 1056, plans children; sets ISSUE_ID=""
  └── issue_load("") ← FAILS → line 1074, tries to reload parent with empty ID
```

## Fix

**File:** `src/barf`

Two changes, both in `loop_plan_split_children()`:

### 1. Save ISSUE_ID before the loop (line ~578)

```bash
loop_plan_split_children() {
    local children_csv="$1"
    local _saved_mode="${MODE}"
    local _saved_issue_id="${ISSUE_ID}"    # ADD THIS
```

### 2. Restore ISSUE_ID instead of clearing it (line ~604-605)

```bash
    MODE="${_saved_mode}"
    ISSUE_ID="${_saved_issue_id}"          # CHANGE from ISSUE_ID=""
}
```

### 3. Fix the misleading comment (line 575)

Change:
```
#   - Resets ISSUE_ID="" after the loop
```
To:
```
#   - Restores ISSUE_ID to caller's value after the loop
```

## Critical Files

- `src/barf` — lines 570–606 (`loop_plan_split_children`) and 1043–1080 (call site)
- `src/lib/issue.sh` — `issue_load()` (the function that throws the error, no change needed)

## Verification

1. Create a build-mode scenario where an issue splits during processing
2. Confirm that after `loop_plan_split_children` completes, the outer loop continues with the
   correct parent issue ID
3. Run the existing bats test suite: `bats tests/unit/run_loop.bats`
4. Add a unit test to `tests/unit/run_loop.bats` asserting `ISSUE_ID` is unchanged after
   `loop_plan_split_children` returns
