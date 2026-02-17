# Deep Analysis: barf-implementation-plan.md Recommendations

## Executive Summary

The implementation plan is **well-structured** and correctly identifies the key architectural distinction: Ralph trusts prompts (simple), Barf enforces with bash (complex). However, I found **14 gaps/issues** ranging from critical implementation blockers to minor inconsistencies.

---

## Critical Issues (Must Fix Before Implementation)

### 1. Context Detection - Now Clarified ✅

**Solution from `02-context-size.md`:**

Parse stream-json output for main context (not subagents):
```bash
# Filter: parent_tool_use_id == null (main context only)
# Sum: cache_creation_input_tokens + cache_read_input_tokens = context size

context_parse_output() {
    local log_file="$1"
    jq -s '
        map(select(.parent_tool_use_id == null and .message.usage))
        | last
        | .message.usage
        | (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0)
    ' "$log_file"
}
```

**Note:** Detection is still reactive (after iteration), but this is acceptable because:
- We detect DURING the multi-turn session via streaming
- Can abort early if threshold hit mid-iteration
- Each iteration is bounded work anyway

**Recommendation:** Stream-parse during execution using `tee` + background jq watcher:
```bash
cat "$PROMPT_FILE" | claude -p ... | tee ".logs/iter_${N}.json" | while read -r line; do
    # Check context on each assistant message
    if echo "$line" | jq -e '.parent_tool_use_id == null' >/dev/null; then
        ctx=$(echo "$line" | jq '.message.usage | (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0)')
        [ "$ctx" -gt "$CONTEXT_THRESHOLD" ] && kill -TERM $CLAUDE_PID
    fi
done
```

---

### 2. Model Configuration - User Decision ✅

**User Decision:** Make models configurable per mode.

**Updated .barfrc structure:**
```bash
# Models (configurable per mode)
PLAN_MODEL="opus"                    # Planning mode
BUILD_MODEL="sonnet"                 # Building mode
EXTENDED_CONTEXT_MODEL="opus"        # Fallback when splits exhausted

# Or override per-project
# PLAN_MODEL="claude-opus-4-5-20251101"
```

**Implementation in lib/config.sh:**
```bash
get_model_for_mode() {
    local mode="$1"
    local extended="${2:-false}"

    if [ "$extended" = "true" ]; then
        echo "${EXTENDED_CONTEXT_MODEL:-opus}"
    else
        case "$mode" in
            plan) echo "${PLAN_MODEL:-opus}" ;;
            build) echo "${BUILD_MODEL:-sonnet}" ;;
            *) echo "${BUILD_MODEL:-sonnet}" ;;
        esac
    fi
}
```

---

### 3. Auto-Split Logic - User Decision ✅

**User Decision:** Claude decides splits (bash orchestrates).

**Implementation approach:**
```bash
# lib/context.sh
handle_context_overflow() {
    local issue_id="$1"
    local split_count=$(issue_get_split_count "$issue_id")

    if [ "$split_count" -lt "$MAX_AUTO_SPLITS" ]; then
        # Claude decides how to split
        echo "Context overflow. Requesting Claude to split issue $issue_id..."

        envsubst < prompts/PROMPT_split.md | claude -p \
            --model "${SPLIT_MODEL:-sonnet}" \
            --dangerously-skip-permissions

        # Validate sub-issues were created
        local children=$(ls issues/${issue_id}-*.md 2>/dev/null | wc -l)
        if [ "$children" -gt 0 ]; then
            issue_update_metadata "$issue_id" "split_count" "$((split_count + 1))"
            issue_update_metadata "$issue_id" "state" "SPLIT"
            return 0  # Retry with sub-issue
        fi
    fi

    # Escalate to extended context or human
    escalate_issue "$issue_id"
}
```

**New prompt file needed:** `prompts/PROMPT_split.md`
```markdown
Issue $BARF_ISSUE_ID has exceeded context limits.

Read issues/$BARF_ISSUE_ID.md and split it into 2-3 sub-issues.

For each sub-issue:
1. Create issues/${BARF_ISSUE_ID}-N.md with subset of requirements
2. Use same frontmatter format, state=NEW
3. Ensure sub-issues are independently completable

Update parent issue metadata: children=[list of sub-issue IDs]
```

---

### 4. Frontmatter Format - User Decision ✅

**User Decision:** KEY=VALUE format (simpler, no yq dependency).

**New issue format:**
```markdown
---
id=001
title=Add authentication system
state=IN_PROGRESS
parent=
children=001-1,001-2
created=2026-02-04
updated=2026-02-04
split_count=0
---

# Add authentication system

## Description
...
```

**Trivial bash parsing in lib/issue.sh:**
```bash
issue_parse_frontmatter() {
    local file="$1"
    local in_frontmatter=false

    while IFS= read -r line; do
        if [[ "$line" == "---" ]]; then
            if $in_frontmatter; then
                break  # End of frontmatter
            fi
            in_frontmatter=true
            continue
        fi

        if $in_frontmatter && [[ "$line" =~ ^([a-z_]+)=(.*)$ ]]; then
            local key="${BASH_REMATCH[1]}"
            local value="${BASH_REMATCH[2]}"
            printf -v "ISSUE_${key^^}" '%s' "$value"
        fi
    done < "$file"
}

# Usage: issue_parse_frontmatter "issues/001.md"
# Result: ISSUE_ID=001, ISSUE_TITLE="Add auth...", ISSUE_STATE=IN_PROGRESS, etc.
```

**Update to implementation plan needed:** Replace all YAML frontmatter examples with KEY=VALUE format.

---

### 5. Prompt Variable Substitution - Implementation ✅

**Problem:** `cat "$PROMPT_FILE"` doesn't expand `$BARF_ISSUE_ID` in file content.

**Solution:** Use `envsubst` (part of gettext package):

```bash
# In main loop
export BARF_ISSUE_ID="$ISSUE_ID"
export BARF_MODE="$MODE"

envsubst < "$PROMPT_FILE" | claude -p \
    --dangerously-skip-permissions \
    --output-format=stream-json \
    --model "$(get_model_for_mode "$MODE")" \
    --verbose | tee ".logs/iteration_${ITERATION}.json"
```

**Dependency:** Add `gettext` to prerequisites (provides `envsubst`).

**Alternative** (no extra dependency): Inline variable expansion with bash:
```bash
eval "cat <<EOF
$(cat "$PROMPT_FILE")
EOF" | claude -p ...
```
But `envsubst` is safer (no code injection risk).

---

## Moderate Issues (Should Fix)

### 6. Missing Test Infrastructure Details

**Problem:** BATS tests need to mock Claude CLI, but plan doesn't specify:
- What stream-json format looks like
- How to simulate context overflow
- How to fake successful/failed iterations

**Recommendation:** Add to plan:
```bash
# tests/fixtures/mock_claude/success_response.json
{"type":"message_start",...}
{"type":"content_block_delta","delta":{"text":"..."}}
{"type":"message_delta","usage":{"input_tokens":1500,"output_tokens":800}}
```

Create `tests/helpers/mock_claude.bash` that intercepts `claude` command.

---

### 7. Auto-Selection Ignores Sub-Issue Priority

**Problem:** `auto_select_issue()` scans for IN_PROGRESS → PLANNED → NEW but doesn't handle:
- Sub-issue 001-1 IN_PROGRESS should be selected before sibling 002

**Recommendation:** Priority order should be:
1. First IN_PROGRESS **leaf** issue (no incomplete children)
2. First PLANNED issue whose parent is complete or non-existent
3. First NEW issue

---

### 8. Git Push Every Iteration is Aggressive

**Problem:** `git push` after every loop can trigger:
- Branch protection CI runs (expensive)
- Rate limiting on large repos
- Noise in commit history

**Recommendation:** Add to .barfrc:
```bash
PUSH_STRATEGY="iteration"  # or "on_complete", "manual"
```

---

### 9. Validation Commands Never Called

**Problem:** .barfrc defines:
```bash
TEST_COMMAND=""
LINT_COMMAND=""
TYPE_CHECK_COMMAND=""
```

But the main loop (lines 262-304) never executes these. The plan relies on prompts to run tests, contradicting "bash enforces critical operations."

**Recommendation:** Add validation step to loop:
```bash
# After Claude iteration, before git push
if [ -n "$TEST_COMMAND" ]; then
    $TEST_COMMAND || { mark_issue_stuck; continue; }
fi
```

---

### 10. Missing AGENTS.md Bootstrap

**Problem:** CLAUDE.md says "Automatically created on first plan/build" but plan doesn't show creation logic.

**Recommendation:** Add to Phase 1.1:
```bash
# lib/agents.sh
agents_ensure_exists() {
    [ -f "$AGENTS_FILE" ] && return
    cat > "$AGENTS_FILE" <<'EOF'
# Operational Guide
## Build Commands
(to be discovered)
## Validation
(to be discovered)
EOF
}
```

---

## Minor Issues (Nice to Fix)

### 11. lib/loop.sh Inconsistency

Plan lists `lib/loop.sh` in files to create (line 651) but also says "(deprecated - logic moves to main barf script)" (line 651).

**Recommendation:** Remove from file list. Loop logic belongs in main `barf` script.

---

### 12. Missing Crash Recovery

**Problem:** If barf crashes mid-iteration, issue state could be inconsistent.

**Recommendation:** Add lockfile mechanism:
```bash
# At iteration start
echo $$ > ".barf.lock"
trap 'rm -f .barf.lock' EXIT

# Check at startup
if [ -f ".barf.lock" ]; then
    warn "Previous run may have crashed. Issue state may need review."
fi
```

---

### 13. Progress Bar Width Hardcoded

PROGRESS.md shows `████████░░` (10 chars) but plan doesn't parameterize.

**Recommendation:** Add to dashboard.sh:
```bash
PROGRESS_BAR_WIDTH=10
```

---

### 14. Missing Dependencies Documentation

**Problem:** BATS, envsubst (gettext), potentially yq are required but not listed.

**Recommendation:** Add DEPENDENCIES.md or section in README:
```markdown
## Prerequisites
- bash >= 4.0
- bats-core (testing)
- gettext (envsubst)
- claude CLI >= 1.0
```

---

## Suggested Priority Order (Updated)

| Priority | Issue | Status |
|----------|-------|--------|
| ~~P0~~ | ~~#3 Auto-split logic~~ | ✅ Resolved: Claude decides |
| ~~P0~~ | ~~#5 Variable substitution~~ | ⚠️ Need envsubst |
| ~~P0~~ | ~~#2 Model name~~ | ✅ Resolved: Configurable per mode |
| ~~P1~~ | ~~#4 YAML parsing~~ | ✅ Resolved: KEY=VALUE format |
| ~~P1~~ | ~~#1 Context detection~~ | ✅ Clarified: stream-json parsing |
| P1 | #6 Test mocking | Still needed |
| P2 | #9 Validation commands | Still needed |
| P2 | #7 Sub-issue priority | Still needed |
| P3 | Others | Polish |

---

## Resolved Questions

1. ✅ **Split strategy:** Claude decides splits, bash orchestrates retry
2. ✅ **Extended context model:** Configurable per mode in .barfrc
3. ✅ **Frontmatter format:** KEY=VALUE (no yq dependency)
4. ⏳ **Push frequency:** Not yet clarified - recommend making configurable

---

## Summary of Required Changes to barf-implementation-plan.md

### Must Update:

1. **Issue frontmatter format** - Change all YAML examples to KEY=VALUE
2. **Add PROMPT_split.md** - New prompt for Claude to split issues
3. **.barfrc model config** - Add EXTENDED_CONTEXT_MODEL, per-mode models
4. **Context parsing** - Add specific jq command for stream-json parsing
5. **Add envsubst** - Document as dependency, use in prompt loading
6. **lib/issue.sh** - Replace YAML parsing with KEY=VALUE parsing

### Should Add:

7. **PUSH_STRATEGY config** - Make git push frequency configurable
8. **Validation execution** - Actually call TEST_COMMAND etc in loop
9. **Sub-issue auto-selection** - Priority for leaf issues
10. **Test mocking strategy** - How to mock Claude CLI in BATS
11. **Crash recovery** - Lockfile mechanism
12. **AGENTS.md bootstrap** - Auto-create if missing

---

## Execution Plan

**User Decision:** Update both documents.

### Completed Edits:
1. ✅ .barfrc - Added EXTENDED_CONTEXT_MODEL, SPLIT_MODEL, PUSH_STRATEGY
2. ✅ Issue Format - Changed YAML to KEY=VALUE
3. ✅ Main Loop - Added envsubst, validation, lockfile, push strategy
4. ✅ Context System - Added jq parsing, Claude-driven splits
5. ✅ Prompts - Added PROMPT_split.md
6. ✅ Critical Files - Updated file list
7. ✅ Design Decisions - Updated YAML→KEY=VALUE
8. ✅ Dependencies - Added new section
9. ✅ All "Sonnet 1M" → "extended context model"

### Pending Edit: Subagent Context Preservation Clarity

**Problem:** The plan mentions subagents but doesn't clearly explain WHY: subagents have their own context windows, so heavy lifting in subagents preserves the main session context.

**Edits to make:**

1. **Core Principles #4** (~line 43) - Expand to explain:
   - Subagents have independent context windows
   - Main agent stays lean (orchestration only)
   - File reads, searches, exploration → subagents
   - Main context preserved for task coordination

2. **Runtime Subagents section** (~line 563) - Add rationale block:
   - Why subagents: context isolation
   - What goes to subagents: expensive operations
   - What stays in main: scheduling, state management

---

## Dependencies to Install Before Implementation

```bash
# Required
sudo apt-get install bats gettext jq

# Or on macOS
brew install bats-core gettext jq
```

---

`★ Insight ─────────────────────────────────────`
**Ralph vs Barf Philosophy:**
- Ralph: ~70 lines bash, ALL intelligence in prompts (works because it's simple)
- Barf: Bash enforces *orchestration* (when to split, retry counts, state machine), Claude handles *judgment* (how to split, what to implement)
- The trap: trying to make bash do AI judgment tasks
- The solution: clear separation - bash = deterministic control flow, Claude = semantic decisions
`─────────────────────────────────────────────────`
