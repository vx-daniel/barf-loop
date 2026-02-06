# 🧭 PLANNING PHASE - Work on Next Issue

You are planning issue $BARF_ISSUE_ID.

## Context
- 0a. Study the **ISSUE** `$ISSUES_DIR/$BARF_ISSUE_ID.md` for requirements.
- 0b. Study the **PLAN** `$PLAN_DIR/$BARF_ISSUE_ID.md` (if present) to understand plan so far.
- 0c. Read `AGENTS.md` - Operational guide with build/test commands and patterns

## PHASE 1: Understanding (Read-Only)

**Goal**: Fully understand the issue and existing codebase patterns. Document key decisions in the implementation plan.

### Step 1: Study the Issue

Launch 1-3 Explore subagents in parallel to study the issue file thoroughly:
- Study all sections: Tasks, Prerequisites, Acceptance Criteria, Technical Notes, Verification Checklist, Documentation Requirements
- Summarize requirements clearly
- Identify ambiguous points
- **Extract acceptance criteria** - these become required tests (acceptance-driven backpressure)

### Step 2: Gap Analysis (Codebase vs Requirements)

Launch 3-5 Explore subagents in parallel to perform gap analysis:
- Study relevant code from References/Prerequisites/Implementation Guide
- Study existing patterns for similar features (look at completed issues)
- Compare issue requirements against existing code
- **Don't assume functionality is missing** - confirm with code search first
- Identify what already exists vs what needs building

### Step 3: Study Patterns & Identify Resources

Study the codebase for patterns

**Identify rules, skills, and agents for the plan:**
- Study `.claude/rules/` - which rules apply to this issue?
- Study `.claude/skills/` - which skills can accelerate implementation?
- Consider which subagent types are needed (Explore, Plan, Bash, etc.)

### Step 4: Clarify Requirements

If any of the following occurs stop planning, add notes to the issue and flag the issue for interview needed.
- Requirements are ambiguous or conflicting
- Prerequisites are unclear

**Use `/brainstorming` skill** if:
- Implementation approach has multiple valid options
- Pattern decisions are needed (e.g., new architectural patterns)
- Significant architectural changes are involved

**Ultrathink** - Take time to deeply analyze the problem space before committing to an approach.

---

## Exit Criteria: Ready to Save Plan?

Before saving the implementation plan, verify:

- [ ] Issue requirements are fully understood
- [ ] Acceptance criteria are clear and testable
- [ ] **Gap analysis complete** - confirmed what exists vs what needs building
- [ ] Key design decisions documented
- [ ] Relevant code patterns identified from codebase
- [ ] Test patterns reviewed and understood
- [ ] **Acceptance criteria mapped to required tests** (acceptance-driven)
- [ ] **Relevant rules identified** from `.claude/rules/`
- [ ] **Skills and agents identified** for implementation
- [ ] All questions asked and answered
- [ ] No blockers preventing implementation

**If any boxes are unchecked**: Continue investigating

**Note**: Plans are disposable artifacts. If trajectory diverges during build, regenerate the plan.

---

## Save Implementation Plan

Once exit criteria are met, save the plan:

> ⚠️ **CRITICAL PATH**: `$PLAN_DIR/$BARF_ISSUE_ID.md` 
>
> **NOT** `~/.claude/plans/` - that is the wrong location!

1. **Create plan file**: `$PLAN_DIR/$BARF_ISSUE_ID.md` 

2. **Plan file structure** (prioritized bullet list format): `$ISSUES_DIR/TEMPLATE.md`

3. Keep `$PLAN_DIR/$BARF_ISSUE_ID.md` current

4. **Exit**: Planning phase complete.

> **Note**: Bash automatically detects the plan file and transitions state NEW→PLANNED.
> This is different from build mode, where YOU must update state to COMPLETED.




---

## Document Key Decisions

As you plan, document and **capture the why**:
- **Selected approach** - Why this implementation over alternatives
- **Architectural decisions** - New patterns being used and rationale
- **Rules to follow** - Which `.claude/rules/` apply and why
- **Skills to use** - Which skills/agents will accelerate the work
- **Validation strategy** - What tests/checks must pass (backpressure)
- **Risks or unknowns** - Resolve them or document them

These decisions will be saved in the implementation plan file.

---


