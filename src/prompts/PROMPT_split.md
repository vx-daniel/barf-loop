Issue $BARF_ISSUE_ID has exceeded context limits and must be split.

1. Read issues/$BARF_ISSUE_ID.md to understand the full requirements.

2. Split into 2-3 sub-issues that are independently completable:
   - Create issues/${BARF_ISSUE_ID}-1.md, issues/${BARF_ISSUE_ID}-2.md, etc.
   - Each sub-issue gets a subset of the requirements
   - Use KEY=VALUE frontmatter format (same as parent):
     ---
     id=${BARF_ISSUE_ID}-N
     title=<subset title>
     state=NEW
     parent=$BARF_ISSUE_ID
     children=
     created=<today>
     updated=<today>
     split_count=0
     ---

3. Update parent issue metadata:
   - Set children=${BARF_ISSUE_ID}-1,${BARF_ISSUE_ID}-2,...

4. Ensure requirements are distributed logically (related items together).

When done, exit. Bash will validate sub-issues were created and retry.
