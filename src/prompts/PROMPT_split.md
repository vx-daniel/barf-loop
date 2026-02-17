Issue $BARF_ISSUE_ID has exceeded context limits and must be split.

1. Read $BARF_ISSUE_FILE to understand the full requirements.

2. Split into 2-3 sub-issues that are independently completable:
   - Create $ISSUES_DIR/${BARF_ISSUE_ID}-1.md, $ISSUES_DIR/${BARF_ISSUE_ID}-2.md, etc.
   - Each sub-issue gets a subset of the requirements
   - Use KEY=VALUE frontmatter format (same as parent):
     ---
     id=${BARF_ISSUE_ID}-N
     title=<subset title>
     state=NEW
     parent=$BARF_ISSUE_ID
     children=
     split_count=0
     ---

3. Update parent issue metadata:
   - Set children=${BARF_ISSUE_ID}-1,${BARF_ISSUE_ID}-2,...
   - Set state=SPLIT

4. Ensure requirements are distributed logically (related items together).

When done, exit. Barf will validate sub-issues were created.
