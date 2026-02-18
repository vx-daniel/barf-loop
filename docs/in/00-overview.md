# Project Overview

## Inspiration
We are creating a new bash script together that is based upon the [Ralph playbook](https://github.com/ClaytonFarr/ralph-playbook)

## Summary
This tool known as `barf` will be a bash script that applies the concepts and builds off the ralph playbook. 



## New Features

### Configuration
There will be `.barfrc` which will contain all configuration values for this script

### Modes
Ralph supports 2 modes 
- plan
- build

barf will support many more modes
- `refinement` : Check issues to ensure there is enough clarity for compleation, any dependency or core decisions are made and documents and the issue is an appropiate sized task for compleating without context compression.
- `plan` - Creates the implmentation plan for the issue with links to documentation, code, and issues to complete the issue. Recommend skills and subagents to complete the task. Compare specs against code (gap analysis). Plans will have clear guidance on tasks,  Acceptance criteria and validation criteria. 
- `build` - Implement the plan and complete each requirement task, check the acceptance checkbox as work is completed and ensure validation criteria is meet. 
- `audit` - A code auidt is performed to ensure all resolved issues compleated all the tasks, the acceptance requirements are implmented and can be validated. Code will need to pass test and linting rules as well follow the rules laid out in `code-compliance.md`. A senior subagent will perform a code review and create additional issues to resolve the issues. 


### Context Management

Claude will regurarly check the size of the context window, if the context exceeds a threshold declared in the config the barf will automatically split the issue and document the progress in the issue.


#### Automatic Context Splitting
When an issue is too large for context:
- Planning/building mode detects context limits
- **Automatically splits** issue into sub-issues
- Retries with smaller scope
- Links sub-issues to parent

#### Progress Notes
When stuck, BARF creates detailed notes:
- What was accomplished
- How we got here (step-by-step)
- What's blocking progress
- What was tried
- Recommendations for next steps

```mermaid
flowchart TD
    A[Context Limit Approaching] --> B{Split Count?}
    B -->|< 3 splits| C[Auto-split into sub-issues]
    B -->|= 3 splits| D[Try Sonnet 1M<br/>extended context model]
    B -->|> 3 splits| E[Create detailed<br/>progress notes<br/>for human review]

    C --> F[Continue with sub-issue]
    D --> G{Success?}
    G -->|Yes| F
    G -->|No| E

    style E fill:#ffebee,stroke:#c62828
    style D fill:#fff3e0,stroke:#e65100
    style C fill:#e8f5e9,stroke:#2e7d32
```

1. **First 3 times**: Automatically split issue into sub-issues
2. **After 3 splits**: Try Sonnet 1M (extended context model)
3. **If still stuck**: Create detailed progress notes for human review



### Sub-issues

Large issues can be split into hierarchical sub-issues:

```
issues/001.md       # Parent issue
issues/001-1.md     # First sub-issue
issues/001-2.md     # Second sub-issue
```

Sub-issues are automatically linked to their parent and processed sequentially.

### Progress Dashboard

The `PROGRESS.md` dashboard provides real-time project visibility:

| Issue | Title | Interview | Plan | Tasks | Progress | Status | Blockers |
|-------|-------|-----------|------|-------|----------|--------|----------|
| 001 | Add authentication | ✓ | ✓ | 8/8 | 100% ████████████ | ✅ Completed | - |
| 002 | API rate limiting | ✓ | ✓ | 3/5 | 60% ███████░░░░░ | 🔨 In Progress | - |

#### Issue States

Issues progress through states:

```mermaid
stateDiagram-v2
    [*] --> NEW
    NEW --> INTERVIEWED
    INTERVIEWED --> PLANNED
    PLANNED --> IN_PROGRESS
    IN_PROGRESS --> COMPLETED
    COMPLETED --> [*]

    PLANNED --> STUCK
    STUCK --> STUCK: progress notes
    STUCK --> SPLIT
    SPLIT --> SPLIT: sub-issues
```






## Phased Development

### Phase 1
This is an MVP and we are going to focus on the basics

1) Create a Progress Dashboard which will have all the issues listed and their current progress
2) plan and build mode
3) context monitoring/splitting



### "Don't Assume Not Implemented"

**Core principle:** Always search the codebase before assuming functionality doesn't exist.

Both plan and build modes explicitly:
1. Use parallel subagents to thoroughly search for existing implementations
2. Look for similar utilities and patterns already in the codebase
3. Avoid duplicating existing functionality

### Explicit Subagent Allocation

Prompts specify exact subagent usage:
- **Planning**: Up to 500 Sonnet subagents for codebase exploration
- **Building**: Up to 500 Sonnet subagents for searches, 1 for validation
- **Complex reasoning**: Opus subagents for debugging and architecture

This keeps main agent context clean while enabling massive parallelization.

### Ultrathink - Request Deep Reasoning

Critical operations include the **Ultrathink** directive for:
- Implementation decisions
- Bug analysis
- Architectural choices
- Test design

Signals to Claude: engage careful thought, not quick response.

### Plans Are Disposable

Plans are cheap to regenerate. If the approach is wrong, create a new one:

```bash
barf plan 001  # Will prompt to overwrite existing plan
```


### Backpressure: Tests MUST Pass

Build mode enforces strict backpressure:
- **Tests MUST pass before commit** - no exceptions
- If unrelated tests fail, fix them as part of the work
- No placeholders, no stubs, no "TODO: implement later"

Prevents technical debt accumulation.

### Main Agent as Scheduler

Main agent schedules work and spawns subagents for execution:
- Expensive operations (file searches, exploration) → subagents
- Keeps main context focused on orchestration
- Avoids polluting context with large file contents
