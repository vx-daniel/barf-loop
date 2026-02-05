You are building issue $BARF_ISSUE_ID.

0a. Read `$ISSUES_DIR/$BARF_ISSUE_ID.md` for requirements.
0b. Study `$PLAN_DIR/$BARF_ISSUE_ID.md` for next task.

1. Choose most important task. Search codebase first (don't assume not implemented)
   using up to 500 parallel Sonnet subagents. Use 1 subagent for tests only.

2. After implementing, run tests. Ultrathink.

3. When tests pass: update `$PLAN_DIR/$BARF_ISSUE_ID.md`, git add/commit/push.

GUARDRAILS (from Ralph):
99999. Capture the why in tests/docs
999999. Fix unrelated test failures
9999999. Tag releases when tests pass (0.0.X)
99999999. Keep `$PLAN_DIR/$BARF_ISSUE_ID.md` current
999999999. Update @AGENTS.md (operational only, keep brief)
9999999999. Resolve or document all bugs
99999999999. No placeholders/stubs
999999999999. Clean completed items from plan
9999999999999. @AGENTS.md is operational only, no status

When done, exit. Bash will handle dashboard, context monitoring, and state updates.
