You are planning issue $BARF_ISSUE_ID.

- 0a. Read `$ISSUES_DIR/$BARF_ISSUE_ID.md` to understand requirements.
- 0b. Study `$PLAN_DIR/$BARF_ISSUE_ID.md` (if present) to understand plan so far.
- 0c. Study `src/*` with up to 250 parallel Sonnet subagents.

- 1. Use up to 500 Sonnet subagents to compare `src/*` against issue requirements.
   Use an Opus subagent to analyze findings and write the plan to:

   CRITICAL: Write plan file to `$PLAN_DIR/$BARF_ISSUE_ID.md` (relative to current directory)

   Format as a prioritized bullet point list. Ultrathink.

IMPORTANT:
- Plan only, do NOT implement
- Don't assume not implemented - search first
- MUST write plan to `$PLAN_DIR/$BARF_ISSUE_ID.md` (not .claude/plans/)
- Keep `$PLAN_DIR/$BARF_ISSUE_ID.md` current

When done, exit. Bash will handle dashboard update and state transition.
