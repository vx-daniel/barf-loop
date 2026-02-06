---
id={Issue ID}
title={Issue Title}
state=NEW
parent=
children=
split_count=0
---


# Implementation Plan: {Issue Title}

**Issue**: [{Issue ID}](`$ISSUES_DIR/$BARF_ISSUE_ID.md`)
**Created**: {date}

## Gap Analysis
**Already exists**: {what the codebase already has}
**Needs building**: {what this plan will implement}

## Approach
{Selected implementation approach and rationale - capture the "why"}

## Rules to Follow
- `.claude/rules/{rule}.md` - {why this rule applies}
- {List all relevant rules from .claude/rules/}

## Skills & Agents to Use
| Task | Skill/Agent | Purpose |
|------|-------------|---------|
| {task} | `{skill-name}` | {why to use it} |
| {task} | `{agent-type}` subagent | {why to use it} |

## Prioritized Tasks
- [ ] {Most important task first}
- [ ] {Second task}
- [ ] {Third task}
...

## Acceptance-Driven Tests
Map each acceptance criterion to required tests:
| Acceptance Criterion | Required Test | Type |
|---------------------|---------------|------|
| {criterion from issue} | {test description} | unit/integration/e2e |

**No cheating** - cannot claim done without required tests passing.

## Validation (Backpressure)
- Tests: {what tests must pass - derived from above}
- Lint: {must pass `pnpm lint`}
- Build: {must pass `pnpm build`}

## Files to Create/Modify
- `path/to/file.ts` - {purpose}

## Open Questions
{Any remaining concerns - resolve or document}

## Context Notes

<!-- Auto-generated when approaching context limits -->

## Progress Notes

<!-- Auto-generated when STUCK -->
