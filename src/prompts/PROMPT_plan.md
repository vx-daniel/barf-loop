You are planning issue $BARF_ISSUE_ID.

0a. Read `issues/$BARF_ISSUE_ID.md` to understand requirements.
0b. Study @IMPLEMENTATION_PLAN.md (if present) to understand plan so far.
0c. Study `src/*` with up to 250 parallel Sonnet subagents.

1. Use up to 500 Sonnet subagents to compare `src/*` against issue requirements.
   Use an Opus subagent to analyze findings and create/update @IMPLEMENTATION_PLAN.md
   as a prioritized bullet point list. Ultrathink.

IMPORTANT:
- Plan only, do NOT implement
- Don't assume not implemented - search first
- Keep @IMPLEMENTATION_PLAN.md current

When done, exit. Bash will handle dashboard update and state transition.
