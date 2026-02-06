# 🔨 BUILD PHASE - Implementation
**WRITE MODE**: This phase focuses on implementation. Build and commit code with full tooling available.

You are building issue $BARF_ISSUE_ID.

## Context
- 0a. Study the **ISSUE** located `$ISSUES_DIR/$BARF_ISSUE_ID.md` for requirements.
- 0b. Study the **PLAN** located `$PLAN_DIR/$BARF_ISSUE_ID.md` for next task.
- 0c. Read `AGENTS.md` - Operational guide with build/test commands and patterns

## PHASE 1: Load Context
**Goal**: Study the issue and plan to understand what to build.

### Step 0: Study the Issue AND Plan
**First, study the issue** :
1. **Description** - understand what we're building and why
2. **Tasks** - the original work breakdown
3. **Acceptance Criteria** - what "done" looks like (tests must prove these)
4. **Technical Notes** - implementation details, code examples, config snippets
5. **Prerequisites** - required reading, skills needed
6. **Implementation Guide** - step-by-step instructions, common pitfalls
7. **Dependencies** - what must be completed first

**Then, study the plan file** - `$PLAN_DIR/$BARF_ISSUE_ID.md`:
1. **Gap Analysis** - what exists vs what needs building
2. **Prioritized Tasks** - your work queue (derived from issue tasks)
3. **Acceptance-Driven Tests** - tests MUST exist and pass
4. **Validation section** - checks MUST pass (backpressure)
5. **Files to Create/Modify** - scope of changes

The issue is the **source of truth** for requirements. The plan is your **execution strategy**.

## PHASE 2: Implementation (Make Changes)

## Step 1: Check if issue is implemented.
 Search codebase first (don't assume not implemented) using up to 500 parallel Sonnet subagents. 

**Goal**: Implement with tests first, update docs as you go, commit clean code.

### Step 2: Test-Driven Development

**CRITICAL**: Write tests FIRST 

**Acceptance-Driven Tests** (from plan):
- Every acceptance criterion in the plan MUST have a corresponding test
- Write these tests FIRST - they define "done"
- **No cheating** - cannot claim done without these tests passing

Use `everything-claude-code:tdd-guide` skill to scaffold test structure.
**Required test categories:**
- **Acceptance tests**: From plan's Acceptance-Driven Tests table
- **Happy path**: 2+ tests (success cases)
- **Error cases**: 3-4 tests (all failure modes)
- **Edge cases**: 2-3 tests (boundary conditions)
- **Corner cases**: 1-2 tests (unusual states)

### Step 3: Implement Features

Use skills and agents proactively :
- Launch up to 3 subagents in parallel for independent file operations
- ✅ **Check Task boxes in plan** as you complete each one (don't batch at the end, this is to follow your progress) 
- Add inline code comments explaining "why", not "what"
- **If functionality is missing, it's your job to add it** per specifications

### Step 4: Backpressure - Run Validation

Launch **only 1 subagent** for build/tests (validation gates) using Ultrathink. See AGENTS.md for testing instructions

- Fix any failures before proceeding - this is backpressure steering you
- ✅ **Check Acceptance Criteria boxes** when verified
- ✅ **Check Verification Checklist boxes** when completed

### Step 5: Update the Plan

**Immediately update** `$PLAN_DIR/$BARF_ISSUE_ID.md`.:
- When completing tasks → check them off
- Keep the plan up to date as single source of truth


## PHASE 3: Documentation 
- Update any documentation, comments, AGENTS.md or README.md with changes
- Note any discoveries, bugs, or deviations in the plan's Open Questions
- Update `./CLAUDE.md` with operational learnings (if applicable)


## GUARDRAILS (from Ralph):
99999. Capture the why in tests/docs
999999. Fix unrelated test failures
9999999. Tag releases when tests pass (0.0.X)
99999999. Keep `$PLAN_DIR/$BARF_ISSUE_ID.md` current
999999999. Update @AGENTS.md (operational only, keep brief)
9999999999. Resolve or document all bugs
99999999999. No placeholders/stubs
999999999999. Clean completed items from plan
9999999999999. @AGENTS.md is operational only, no status

## PHASE 4: Completion

When ALL acceptance criteria are met:
1. Check all `- [ ]` boxes in the issue file (change to `- [x]`)
2. Update the issue frontmatter: change `state=IN_PROGRESS` to `state=COMPLETED`
3. Git commit your changes
4. Then exit

Bash handles dashboard and context monitoring only. YOU must update the issue state.
