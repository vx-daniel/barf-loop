# Fix: Split Creates Child Issues in Wrong Directory

## Context

When a split is triggered, Claude creates child issue files in a hardcoded `issues/` directory instead of the configured `ISSUES_DIR` (e.g., `planning/phase-1`). After the split iteration, `issue_validate_split()` looks for children via `get_issue_path()` which uses `ISSUES_DIR` — directory mismatch → "Missing child issues" warning → split appears to fail even though the files exist (just in the wrong place).

Every split in the batch run hit this: PH1-S2-DEVICE-LIST-PAGE, PH1-S2-DEVICE-SCHEMA, PH1-S2-DEVICE-STATUS-ENUM, PH1-S2-DEVICE-TYPES-ENUM, PH1-S2-PRE-PROVISIONED-FLOW, PH1-S2-QR-NFC-PAYLOAD.

**Root cause:** `src/prompts/PROMPT_split.md` line 6 hardcodes `issues/` instead of using `$ISSUES_DIR`:
```
Create issues/${BARF_ISSUE_ID}-1.md   ← hardcoded
```
Should be:
```
Create $ISSUES_DIR/${BARF_ISSUE_ID}-1.md   ← uses config
```

`substitute_prompt_vars()` in `src/lib/core.sh:127` already handles `$ISSUES_DIR` substitution.

## Files to Modify

- `src/prompts/PROMPT_split.md` — replace hardcoded `issues/` with `$ISSUES_DIR/`

## Changes

Replace line 6:
```
   - Create issues/${BARF_ISSUE_ID}-1.md, issues/${BARF_ISSUE_ID}-2.md, etc.
```
With:
```
   - Create $ISSUES_DIR/${BARF_ISSUE_ID}-1.md, $ISSUES_DIR/${BARF_ISSUE_ID}-2.md, etc.
```

That's the only change needed. `substitute_prompt_vars()` already substitutes `$ISSUES_DIR` → the configured value.

## Verification

1. `bats tests/unit/` — no regressions
2. Grep all prompts for hardcoded `issues/` to confirm no other instances: `grep -n 'issues/' src/prompts/*.md`
3. Manual: run `barf build` on the target project with an issue that triggers split, confirm children are created in `planning/phase-1/` and validation passes
