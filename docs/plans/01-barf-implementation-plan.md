# Barf Implementation Plan

## Overview

Barf is a bash-based AI workflow orchestration tool extending Ralph's core loop architecture with operational visibility, context management, and structured recovery paths. Phase 1 implements: progress dashboard, plan/build modes, and automatic context splitting.

---

## Review Decisions Summary

Changes incorporated from specialist reviews (context-manager, tooling-engineer, cli-developer):

| Decision | Source | Impact |
|----------|--------|--------|
| Phase 0 CLI Foundation | CLI | New phase before 1.1 |
| GNU-style flags | CLI | `--issue=001 --max=10` |
| Strict mode validation | CLI | Die on invalid mode |
| Exit codes 0-6 | CLI | Defined error codes |
| Progress feedback | CLI | Iteration headers, spinners |
| Three-tier modules | Tooling | core→issue→main dependency order |
| Plugin system | Tooling | `plugins/*.plugin.sh` |
| Logging framework | Tooling | `lib/log.sh` with levels |
| Fail fast config | Tooling | Validate on load |
| Dependency checks | Tooling | Startup verification |
| NDJSON parsing fix | Context | Line-by-line, not slurp |
| Model context limits | Context | Lookup table per model |
| File rename lock | Context | `.working` suffix |
| State machine validation | Context | Die on invalid transition |

---

## Architecture

### Ralph vs Barf: Key Difference

**Ralph's Pattern:**
- Simple loop (~70 lines bash)
- ALL intelligence in prompts
- Prompts tell Claude what to do
- Works because Ralph is simple

**Barf's Pattern:**
- Bash enforces critical operations
- Prompts stay minimal (save context)
- Bash guarantees execution
- Required because barf has mandatory operations that can't be optional

| Responsibility | Ralph | Barf |
|----------------|-------|------|
| Loop mechanism | ✅ Bash | ✅ Bash |
| Task selection | ❌ Prompt | ❌ Prompt |
| Context monitoring | N/A | ✅ **Bash (mandatory)** |
| Dashboard generation | N/A | ✅ **Bash (mandatory)** |
| Auto-split logic | N/A | ✅ **Bash (mandatory)** |
| State transitions | N/A | ✅ **Bash (mandatory)** |
| Gap analysis | ❌ Prompt | ❌ Prompt |
| Implementation | ❌ Prompt | ❌ Prompt |
| Testing | ❌ Prompt | ❌ Prompt |

✅ = Bash enforces
❌ = Prompt handles

### Core Principles (Inherited from Ralph)

1. **Deterministic Outer Loop** - Bash loop feeds prompts to Claude CLI, one task per iteration
2. **Fresh Context Per Task** - Each iteration starts clean, preventing context pollution
3. **File I/O as IPC** - Disk state (IMPLEMENTATION_PLAN.md, issues/*.md) acts as shared memory
4. **Subagent Parallelization for Context Preservation** - Subagents have **independent context windows**. By delegating file reads, codebase searches, and exploration to subagents, the main session context stays lean and focused on orchestration. Use 500+ subagents for searches, 1 for tests (backpressure)
5. **Backpressure Validation** - Tests must pass before commit

### New Capabilities (Barf Extensions - Bash Enforced)

1. **Progress Dashboard** - Bash generates PROGRESS.md every iteration (guaranteed)
2. **Context Monitoring** - Bash parses Claude output, enforces threshold (can't be ignored)
3. **Sub-Issue Hierarchy** - Bash creates 001-1.md, updates metadata (automatic)
4. **Escalation Path** - Bash implements 3x → extended context model → progress notes (enforced)
5. **Explicit State Machine** - Bash transitions NEW → PLANNED → IN_PROGRESS → COMPLETED (validated, die on invalid)
6. **Configuration** - .barfrc for centralized settings (fail fast validation)
7. **Atomic State Updates** - File rename lock (.working suffix) prevents concurrent corruption
8. **Plugin System** - Extensible modes via plugins/*.plugin.sh
9. **Logging Framework** - Structured logging with levels (DEBUG/INFO/WARN/ERROR)

## File Structure

```
project-root/
├── .barfrc                          # Configuration (new)
├── barf                             # Main CLI script (new)
├── PROGRESS.md                      # Dashboard (auto-generated)
├── AGENTS.md                        # Operational guide (Ralph pattern)
├── issues/                          # Issue files (replaces specs/)
│   ├── 001.md                       # Parent issue
│   ├── 001-1.md                     # Sub-issue (auto-generated)
│   └── 002.md
├── interview/
│   ├── in/                          # Source materials (human input)
│   └── out/                         # Agent output (auto-generated)
├── src/                             # Application code
├── .logs/                           # Execution logs
└── prompts/                         # Prompt templates
    ├── PROMPT_plan.md               # Planning mode instructions
    ├── PROMPT_build.md              # Building mode instructions
    ├── PROMPT_refinement.md         # (Phase 2)
    └── PROMPT_audit.md              # (Phase 2)
```

## Component Design

### 1. .barfrc Configuration

```bash
# Context management
CONTEXT_USAGE_PERCENT=75              # Trigger split at 75% of model limit
MAX_AUTO_SPLITS=3                     # Attempts before extended context model

# Model context limits (lookup table)
declare -A MODEL_CONTEXT_LIMITS=(
    ["opus"]=200000
    ["sonnet"]=200000
    ["haiku"]=200000
    ["sonnet-1m"]=1000000
)

# Paths (configurable)
ISSUES_DIR="issues"                   # Issue files location
INTERVIEW_IN_DIR="interview/in"       # Input materials
INTERVIEW_OUT_DIR="interview/out"     # Agent output
PROGRESS_FILE="PROGRESS.md"           # Dashboard location
AGENTS_FILE="AGENTS.md"               # Operational guide
PLAN_FILE="IMPLEMENTATION_PLAN.md"    # Task tracking

# Modes
DEFAULT_MODE="build"                  # Default: build, plan, refinement, audit
MAX_ITERATIONS=0                      # 0=unlimited, N=stop after N

# Validation (backpressure)
TEST_COMMAND=""                       # Project-specific, e.g., "npm test"
LINT_COMMAND=""                       # e.g., "npm run lint"
TYPE_CHECK_COMMAND=""                 # e.g., "tsc --noEmit"

# Models (configurable per mode)
PLAN_MODEL="opus"                     # Planning (complex reasoning)
BUILD_MODEL="sonnet"                  # Building (speed)
SPLIT_MODEL="sonnet"                  # Issue splitting
EXTENDED_CONTEXT_MODEL="opus"         # Fallback when splits exhausted

# Git behavior
PUSH_STRATEGY="iteration"             # "iteration", "on_complete", or "manual"
```

### 2. Issue File Format (issues/NNN.md)

**Note:** Uses KEY=VALUE frontmatter (not YAML) for trivial bash parsing without yq dependency.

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
Implement user authentication with JWT tokens...

## Requirements
- [ ] User login endpoint
- [ ] Token generation
- [ ] Token validation middleware
- [ ] Password hashing

## Acceptance Criteria
1. Users can log in with email/password
2. Tokens expire after 24 hours
3. Protected routes require valid tokens

## Context Notes
<!-- Auto-generated when approaching context limits -->

## Progress Notes
<!-- Auto-generated when STUCK -->
```

### 3. PROGRESS.md Dashboard Format

```markdown
# Project Progress Dashboard

Updated: 2026-02-04 09:30:00

| Issue | Title | State | Tasks | Progress | Blockers |
|-------|-------|-------|-------|----------|----------|
| 001 | Authentication | 🔨 IN_PROGRESS | 3/4 | 75% ████████░ | - |
| 001-1 | JWT library | ✅ COMPLETED | 2/2 | 100% ██████████ | - |
| 002 | Rate limiting | 📝 PLANNED | 0/5 | 0% ░░░░░░░░░░ | - |

## State Legend
- 🆕 NEW - Issue created
- ✏️ INTERVIEWED - Clarity confirmed (refinement mode)
- 📝 PLANNED - Implementation plan exists
- 🔨 IN_PROGRESS - Actively being built
- ⚠️ STUCK - Blocked or context issues
- ✅ COMPLETED - Done and validated
- 🔄 SPLIT - Divided into sub-issues
```

### 4. Main Script (barf) - BASH ENFORCES CRITICAL OPERATIONS

**Key Insight:** Ralph can trust prompts because it's simple. Barf has critical requirements that MUST be enforced by bash, not left to prompt adherence.

**Bash Responsibilities (MANDATORY - Can't be ignored):**
- Parse CLI arguments (mode, issue ID, max iterations)
- Load .barfrc configuration
- Monitor context size from Claude output (parse JSON stream)
- Enforce auto-split when threshold exceeded
- Generate PROGRESS.md after each iteration (scan issues/*.md, calculate progress)
- Enforce state transitions (update issue metadata)
- Handle escalation path (3x split → extended context model → progress notes)
- Update issue timestamps and metadata
- Select and load prompt file
- Pipe prompt to Claude CLI
- Push to git after each iteration

**Prompt Responsibilities (Task-focused - Saves context):**
- Planning logic (study specs, gap analysis, prioritize tasks)
- Building logic (implement, test, commit)
- Reference issue ID via environment variable
- Read IMPLEMENTATION_PLAN.md
- Keep prompts MINIMAL to save context

**CLI interface (GNU-style flags):**
```bash
barf build [--issue=001] [--max=10] [--model=sonnet]
barf plan [--issue=001] [--max=5]
barf status [--format=json|markdown|text]
barf --help                # Show help
barf build --help          # Command-specific help
barf --version             # Show version
```

**Exit codes:**
```bash
readonly EXIT_SUCCESS=0
readonly EXIT_GENERAL_ERROR=1
readonly EXIT_INVALID_USAGE=2
readonly EXIT_ISSUE_NOT_FOUND=3
readonly EXIT_TESTS_FAILED=4
readonly EXIT_CONTEXT_OVERFLOW=5
readonly EXIT_MISSING_DEPENDENCY=6
```

**Mode validation (strict - die on invalid):**
```bash
VALID_MODES="plan build status"
MODE="${1:-}"

if [[ -z "$MODE" ]]; then
    die $EXIT_INVALID_USAGE "No mode specified. Try 'barf --help'"
fi

if ! echo "$VALID_MODES" | grep -qw "$MODE"; then
    die $EXIT_INVALID_USAGE "Invalid mode '$MODE'. Valid modes: $VALID_MODES"
fi
```

**Auto-selection logic (when no issue ID provided):**
```bash
# Priority order:
# 1. First IN_PROGRESS issue (resume existing work)
# 2. First PLANNED issue (ready to build)
# 3. First NEW issue (needs planning)
# 4. Error if no issues found

auto_select_issue() {
    local mode=$1

    # Scan issues directory
    for state in IN_PROGRESS PLANNED NEW; do
        local issue=$(find_first_issue_by_state "$state")
        if [ -n "$issue" ]; then
            echo "$issue"
            return 0
        fi
    done

    die "No issues available to work on"
}
```

**Actual loop (bash enforces guarantees):**
```bash
#!/bin/bash
set -euo pipefail  # Defensive patterns

# Load Tier 1 libraries (no dependencies)
source lib/core.sh
source lib/errors.sh
source lib/log.sh
source lib/config.sh
source lib/output.sh
source lib/plugins.sh

# Check dependencies FIRST
check_dependencies

# Load and validate config (fail fast)
load_config

# Load Tier 2 libraries (depend on Tier 1)
source lib/issue.sh
source lib/context.sh
source lib/dashboard.sh
source lib/agents.sh

# Parse arguments (GNU-style flags)
MODE=""
ISSUE_ID=""
MAX_ITERATIONS=0

parse_args() {
    [[ $# -eq 0 ]] && { show_help; exit $EXIT_SUCCESS; }
    [[ "$1" == "--help" || "$1" == "-h" ]] && { show_help; exit $EXIT_SUCCESS; }
    [[ "$1" == "--version" || "$1" == "-v" ]] && { show_version; exit $EXIT_SUCCESS; }

    MODE="$1"; shift
    validate_mode "$MODE"

    while [[ $# -gt 0 ]]; do
        case "$1" in
            --issue=*) ISSUE_ID="${1#*=}"; shift ;;
            --max=*) MAX_ITERATIONS="${1#*=}"; shift ;;
            --model=*) MODEL_OVERRIDE="${1#*=}"; shift ;;
            -h|--help) show_command_help "$MODE"; exit $EXIT_SUCCESS ;;
            *) die $EXIT_INVALID_USAGE "Unknown option: $1" ;;
        esac
    done
}

parse_args "$@"

# Discover plugins
discover_plugins

# Crash recovery: check for .working files
check_incomplete_work

# Bootstrap AGENTS.md if missing
agents_ensure_exists

# Auto-select issue if not provided
if [[ -z "$ISSUE_ID" ]]; then
    ISSUE_ID=$(auto_select_issue "$MODE")
    log_info "Auto-selected issue: $ISSUE_ID"
fi

# Validate issue exists
issue_exists "$ISSUE_ID" || die $EXIT_ISSUE_NOT_FOUND "Issue $ISSUE_ID not found

Searched for: issues/$ISSUE_ID.md
Directory contents:
$(ls -1 issues/*.md 2>/dev/null | head -5 || echo '  (none)')

To create a new issue:
  cp issues/TEMPLATE.md issues/$ISSUE_ID.md"

# Select prompt file (or use plugin)
MODEL=$(get_model_for_mode "$MODE")
if [[ -n "${PLUGINS[$MODE]:-}" ]]; then
    PROMPT_FILE=$(plugin_prompt)
    MODEL=$(plugin_model)
else
    PROMPT_FILE="prompts/PROMPT_${MODE}.md"
fi
[[ ! -f "$PROMPT_FILE" ]] && die $EXIT_GENERAL_ERROR "Prompt $PROMPT_FILE not found"

# Lock issue for exclusive access
issue_lock "$ISSUE_ID"
trap 'issue_unlock "$ISSUE_ID"' EXIT

# Main loop
ITERATION=0
START_TIME=$(date +%s)

while true; do
    (( MAX_ITERATIONS > 0 && ITERATION >= MAX_ITERATIONS )) && break

    # Progress feedback
    iteration_header "$ITERATION" "$ISSUE_ID" "$MODE" "$MODEL"

    # Load issue state
    issue_load "$ISSUE_ID"

    # Check context from previous iteration
    if context_exceeded "$ISSUE_ID" "$MODEL"; then
        handle_context_overflow "$ISSUE_ID"
        continue  # Retry with sub-issue or different model
    fi

    # Export for prompt variable substitution
    export BARF_ISSUE_ID="$ISSUE_ID"
    export BARF_MODE="$MODE"

    # Run Claude with envsubst for variable expansion
    local iter_start=$(date +%s)
    spinner "Running Claude"
    envsubst < "$PROMPT_FILE" | claude -p \
        --dangerously-skip-permissions \
        --output-format=stream-json \
        --model "$MODEL" \
        --verbose | tee ".logs/iteration_${ITERATION}.json"
    spinner_done "$(( $(date +%s) - iter_start ))"

    # Parse context size from output
    context_parse_output ".logs/iteration_${ITERATION}.json" "$ISSUE_ID"

    # Run validation commands (bash enforces backpressure)
    if [[ -n "${TEST_COMMAND:-}" ]]; then
        spinner "Running tests"
        $TEST_COMMAND || { issue_mark_stuck "$ISSUE_ID" "Tests failed"; continue; }
        spinner_done "0"
    fi
    if [[ -n "${LINT_COMMAND:-}" ]]; then
        spinner "Running lint"
        $LINT_COMMAND || { issue_mark_stuck "$ISSUE_ID" "Lint failed"; continue; }
        spinner_done "0"
    fi
    if [[ -n "${TYPE_CHECK_COMMAND:-}" ]]; then
        spinner "Running type check"
        $TYPE_CHECK_COMMAND || { issue_mark_stuck "$ISSUE_ID" "Type check failed"; continue; }
        spinner_done "0"
    fi

    # Update issue state (validates transition)
    state_transition "$ISSUE_ID" "$(next_state_for_mode "$MODE")"

    # Regenerate dashboard (bash enforces)
    dashboard_generate

    # Push changes based on strategy
    if [[ "${PUSH_STRATEGY:-iteration}" == "iteration" ]]; then
        git push origin "$(git branch --show-current)" 2>/dev/null || \
            git push -u origin "$(git branch --show-current)"
    fi

    ITERATION=$((ITERATION + 1))

    # Check if issue complete
    if issue_is_complete "$ISSUE_ID"; then
        completion_summary "$ISSUE_ID" "$ITERATION"
        # Push on complete if strategy is on_complete
        if [ "${PUSH_STRATEGY:-}" = "on_complete" ]; then
            git push origin "$(git branch --show-current)" 2>/dev/null || \
                git push -u origin "$(git branch --show-current)"
        fi
        break
    fi

    echo "======================== LOOP $ITERATION ========================"
done
```

**Why this works:**
- Context monitoring: Bash parses Claude output, enforces splits
- Dashboard: Bash regenerates PROGRESS.md every iteration (guaranteed)
- Auto-split: Bash creates sub-issues, updates metadata (can't be skipped)
- State machine: Bash enforces transitions (not just tracked)
- Prompts stay minimal: More context for actual work

### 5. Context Management System

**Detection (parsing stream-json output):**

From Claude CLI's `--output-format=stream-json`, extract token counts:
- Filter for `parent_tool_use_id == null` (main context, not subagents)
- Sum `cache_creation_input_tokens + cache_read_input_tokens` = current context size

```bash
# lib/context.sh

# NDJSON parsing - line by line, NOT slurp (fixes memory issue)
context_parse_output() {
    local log_file="$1"
    local issue_id="$2"

    [[ ! -f "$log_file" ]] && { log_warn "Log file missing: $log_file"; return 1; }
    [[ ! -s "$log_file" ]] && { log_warn "Log file empty: $log_file"; return 1; }

    # Parse NDJSON stream line-by-line (NOT slurped)
    local ctx_size
    ctx_size=$(grep -v '^$' "$log_file" | \
        jq -r 'select(.type == "message_stop" and .message.usage != null)
               | .message.usage
               | (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0)' | \
        tail -1)

    # Validate result is numeric
    if [[ ! "$ctx_size" =~ ^[0-9]+$ ]]; then
        log_warn "Failed to parse context size from $log_file"
        echo "0" > ".barf_context_${issue_id}_error"
        return 1
    fi

    echo "$ctx_size" > ".barf_context_${issue_id}"
    date +%s > ".barf_context_${issue_id}_timestamp"
}

# Model-specific context threshold
get_context_threshold() {
    local model="$1"
    local limit="${MODEL_CONTEXT_LIMITS[$model]:-200000}"
    echo $(( limit * CONTEXT_USAGE_PERCENT / 100 ))
}

context_exceeded() {
    local issue_id="$1"
    local model="${2:-sonnet}"
    local ctx_file=".barf_context_${issue_id}"

    [[ ! -f "$ctx_file" ]] && return 1

    local ctx_size threshold
    ctx_size=$(cat "$ctx_file")
    threshold=$(get_context_threshold "$model")

    (( ctx_size > threshold ))
}
```

**Escalation logic (Claude decides how to split):**
```bash
handle_context_overflow() {
    local issue_id="$1"
    local split_count
    split_count=$(issue_get_split_count "$issue_id")

    if [ "$split_count" -lt "${MAX_AUTO_SPLITS:-3}" ]; then
        # Claude decides how to split
        echo "Context overflow. Requesting Claude to split issue $issue_id..."

        export BARF_ISSUE_ID="$issue_id"
        envsubst < prompts/PROMPT_split.md | claude -p \
            --model "${SPLIT_MODEL:-sonnet}" \
            --dangerously-skip-permissions

        # Validate sub-issues were created
        local children
        children=$(ls "issues/${issue_id}-"*.md 2>/dev/null | wc -l)
        if [ "$children" -gt 0 ]; then
            issue_update_metadata "$issue_id" "split_count" "$((split_count + 1))"
            issue_update_metadata "$issue_id" "state" "SPLIT"
            return 0  # Retry with sub-issue
        fi
    elif [ "$split_count" -eq "${MAX_AUTO_SPLITS:-3}" ]; then
        # Try extended context model
        echo "Max splits reached. Trying extended context model..."
        issue_update_metadata "$issue_id" "use_extended_model" "true"
        return 0
    else
        # Human review needed
        create_progress_notes "$issue_id"
        issue_mark_stuck "$issue_id" "Context limits exceeded after all escalation"
        return 1
    fi
}
```

**Sub-issue creation (by Claude via PROMPT_split.md):**
```bash
# Parent: issues/001.md
# Claude creates: issues/001-1.md, issues/001-2.md
# Claude updates parent: children=001-1,001-2
# Bash validates and retries with first sub-issue
```

### 6. State Machine Validation

**Valid transitions (die on invalid):**
```bash
# lib/issue.sh
declare -A VALID_TRANSITIONS=(
    ["NEW"]="INTERVIEWED PLANNED"
    ["INTERVIEWED"]="PLANNED"
    ["PLANNED"]="IN_PROGRESS STUCK SPLIT"
    ["IN_PROGRESS"]="COMPLETED STUCK SPLIT"
    ["STUCK"]="PLANNED SPLIT"
    ["SPLIT"]="COMPLETED"
    ["COMPLETED"]=""
)

state_transition() {
    local issue_id="$1"
    local new_state="$2"
    local current_state
    current_state=$(issue_get_state "$issue_id")

    local valid="${VALID_TRANSITIONS[$current_state]}"

    if [[ ! " $valid " =~ " $new_state " ]]; then
        die $EXIT_GENERAL_ERROR "Invalid state transition: $current_state → $new_state (issue $issue_id)"
    fi

    issue_set_state "$issue_id" "$new_state"
}
```

### 7. Atomic State Updates (File Lock)

**File rename lock prevents concurrent corruption:**
```bash
# lib/issue.sh

# Lock issue for exclusive access
issue_lock() {
    local issue_id="$1"
    local issue_file="issues/${issue_id}.md"
    local working_file="issues/${issue_id}.md.working"

    if [[ -f "$working_file" ]]; then
        die $EXIT_GENERAL_ERROR "Issue $issue_id is locked (found $working_file)"
    fi

    mv "$issue_file" "$working_file"
    echo "$working_file"
}

# Unlock issue
issue_unlock() {
    local issue_id="$1"
    local working_file="issues/${issue_id}.md.working"
    local issue_file="issues/${issue_id}.md"

    mv "$working_file" "$issue_file"
}

# Crash recovery - prompt user
check_incomplete_work() {
    for f in issues/*.working; do
        [[ -f "$f" ]] || continue
        local id
        id=$(basename "$f" .md.working)
        echo "Found incomplete work: issue $id"
        echo "  1) Continue where left off"
        echo "  2) Reset (discard progress)"
        read -rp "Choice [1/2]: " choice
        case "$choice" in
            1) ISSUE_ID="$id"; RESUME_MODE=true ;;
            2) mv "$f" "issues/${id}.md" ;;
            *) die $EXIT_INVALID_USAGE "Invalid choice" ;;
        esac
    done
}
```

### 8. Logging Framework

```bash
# lib/log.sh
LOG_LEVEL="${LOG_LEVEL:-INFO}"
LOG_FILE="${LOG_FILE:-.logs/barf.log}"

declare -A LOG_LEVELS=([DEBUG]=0 [INFO]=1 [WARN]=2 [ERROR]=3)

log() {
    local level="$1"; shift
    local current="${LOG_LEVELS[$LOG_LEVEL]:-1}"
    local target="${LOG_LEVELS[$level]:-1}"

    (( target >= current )) || return 0

    local msg="[$(date '+%Y-%m-%d %H:%M:%S')] [$level] $*"
    mkdir -p "$(dirname "$LOG_FILE")"
    echo "$msg" >> "$LOG_FILE"
    [[ "$level" == "ERROR" ]] && echo "$msg" >&2
}

log_debug() { log DEBUG "$@"; }
log_info()  { log INFO "$@"; }
log_warn()  { log WARN "$@"; }
log_error() { log ERROR "$@"; }
```

### 9. Plugin System

```bash
# lib/plugins.sh
PLUGIN_DIR="${PLUGIN_DIR:-plugins}"

declare -A PLUGINS

discover_plugins() {
    for plugin in "$PLUGIN_DIR"/*.plugin.sh; do
        [[ -f "$plugin" ]] || continue
        source "$plugin"
        local name
        name=$(plugin_name)
        PLUGINS["$name"]="$plugin"
        log_debug "Registered plugin: $name"
    done
}

# Example plugin: plugins/analyze.plugin.sh
# plugin_name() { echo "analyze"; }
# plugin_description() { echo "Deep code analysis mode"; }
# plugin_model() { echo "opus"; }
# plugin_prompt() { echo "prompts/PROMPT_analyze.md"; }
```

### 10. Dependency Checks

```bash
# lib/core.sh

check_bash_version() {
    if ((BASH_VERSINFO[0] < 4)); then
        echo "Error: barf requires bash 4.0+" >&2
        echo "Current: $BASH_VERSION" >&2
        echo "Install: brew install bash (macOS)" >&2
        exit $EXIT_MISSING_DEPENDENCY
    fi
}

require_command() {
    local cmd="$1"
    if ! command -v "$cmd" &>/dev/null; then
        die $EXIT_MISSING_DEPENDENCY "Required command not found: $cmd
Install:
  macOS:  brew install $cmd
  Ubuntu: sudo apt install $cmd"
    fi
}

check_dependencies() {
    check_bash_version
    require_command jq
    require_command envsubst
    # Optional: require_command bats  # Only for testing
}
```

### 11. Progress Feedback

```bash
# lib/output.sh

iteration_header() {
    local iteration="$1"
    local issue_id="$2"
    local mode="$3"
    local model="$4"

    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "🔨 ITERATION $iteration - Issue $issue_id"
    echo "Mode: $mode | Model: $model"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
}

spinner() {
    local message="$1"
    echo -n "⏳ $message... "
}

spinner_done() {
    local duration="$1"
    echo "✓ Done (${duration}s)"
}

completion_summary() {
    local issue_id="$1"
    local iterations="$2"

    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "✅ Issue $issue_id completed in $iterations iterations"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
}
```

### 12. Prompt Templates - MINIMAL & TASK-FOCUSED

**Critical:** Prompts stay MINIMAL to save context. Operational logic is in bash, not prompts.

**PROMPT_plan.md** - Planning mode (based on Ralph, but minimal):
```markdown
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
```

**PROMPT_build.md** - Building mode (based on Ralph, but minimal):
```markdown
You are building issue $BARF_ISSUE_ID.

0a. Read `issues/$BARF_ISSUE_ID.md` for requirements.
0b. Study @IMPLEMENTATION_PLAN.md for next task.

1. Choose most important task. Search codebase first (don't assume not implemented)
   using up to 500 parallel Sonnet subagents. Use 1 subagent for tests only.

2. After implementing, run tests. Ultrathink.

3. When tests pass: update @IMPLEMENTATION_PLAN.md, git add/commit/push.

GUARDRAILS (from Ralph):
99999. Capture the why in tests/docs
999999. Fix unrelated test failures
9999999. Tag releases when tests pass (0.0.X)
99999999. Keep @IMPLEMENTATION_PLAN.md current
999999999. Update @AGENTS.md (operational only, keep brief)
9999999999. Resolve or document all bugs
99999999999. No placeholders/stubs
999999999999. Clean completed items from plan
9999999999999. @AGENTS.md is operational only, no status

When done, exit. Bash will handle dashboard, context monitoring, and state updates.
```

**PROMPT_split.md** - Issue splitting (when context overflow detected):
```markdown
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
```

**What bash does (not prompts):**
- Context monitoring & auto-split orchestration
- PROGRESS.md generation
- Issue state transitions
- Metadata updates
- Escalation logic
- Validation command execution

### 7. Progress Dashboard Generator

**Function: update_progress_dashboard()**

```bash
update_progress_dashboard() {
    # Scan all issues in $ISSUES_DIR
    # Parse YAML frontmatter for state
    # Count completed tasks vs total tasks
    # Calculate progress percentage
    # Detect blockers (parent not complete, dependencies)
    # Render markdown table
    # Write to $PROGRESS_FILE
}
```

**Triggers:**
- After each loop iteration
- On manual `barf status` command
- After issue state changes

## Subagent Strategy

### Development Phase Subagents

**Phase 1.1 - Core Infrastructure:**
- **cli-developer** (1 agent) - Design barf CLI interface and argument parsing
- **bash-linux skill** - Modern bash patterns for script structure
- **bash-defensive-patterns skill** - Error handling and safety checks

**Phase 1.2 - Progress Dashboard:**
- **documentation-engineer** (1 agent) - Design PROGRESS.md format and rendering
- **tooling-engineer** (1 agent) - Build dashboard generator and issue scanner

**Phase 1.3 - Context Management:**
- **error-detective** (1 agent) - Design context overflow detection logic
- **prompt-engineer** (1 agent) - Design prompts for Claude CLI integration

**Phase 1.4 - Testing:**
- **bats-testing-patterns skill** - MANDATORY for all test development
- **code-reviewer** (1 agent) - Review all bash code before completion

### Runtime Subagents (Barf Execution)

**Why Subagents? Context Preservation.**

Subagents have **independent context windows** separate from the main session. This is critical because:
- **Main agent stays lean** - Only orchestration logic (task selection, state management, scheduling)
- **Expensive operations → subagents** - File reads, codebase searches, exploration, analysis
- **Context never overflows** - Heavy lifting happens in isolated subagent contexts
- **Main context preserved** - Available for coordination across the entire session

| Operation | Where | Why |
|-----------|-------|-----|
| Task selection | Main | Needs session continuity |
| File reads/searches | Subagent | Consumes context, isolated |
| Code analysis | Subagent | Large output, isolated |
| Gap analysis | Subagent (Opus) | Complex reasoning, isolated |
| Test execution | Subagent (1 only) | Backpressure, isolated |
| State updates | Main | Needs session continuity |

During actual barf execution (plan/build modes), barf will spawn:

**Plan Mode:**
- Up to 250 parallel Sonnet subagents for codebase exploration
- 1 Opus subagent for complex reasoning (gap analysis)

**Build Mode:**
- Up to 500 parallel Sonnet subagents for searches and file reads
- 1 Sonnet subagent for test execution (backpressure bottleneck)
- 1 Opus subagent for complex debugging when needed

## Implementation Approach

### Required Skills (Invoke Before Implementation)

All bash implementation work MUST leverage these project skills:

1. **bash-defensive-patterns** (MANDATORY) - Apply throughout all script development
   - Use strict error handling (`set -euo pipefail`)
   - Implement comprehensive input validation
   - Add safety checks for file operations
   - Production-grade logging and error messages
   - Proper cleanup on exit (trap handlers)

2. **bash-linux** (MANDATORY) - Apply for command construction and patterns
   - Modern bash syntax and idioms
   - Efficient command chaining (`&&`, `||`, `;`)
   - Proper piping and redirection
   - Process substitution where appropriate
   - Path handling and quoting

3. **bats-testing-patterns** (MANDATORY) - Apply for ALL test suite development
   - **REQUIRED:** Every bash function MUST have BATS tests
   - Unit tests for all functions (config parser, issue parser, dashboard, etc.)
   - Integration tests for mode execution
   - End-to-end tests for full workflows
   - Fixtures for test issues and configs
   - Mock Claude CLI responses for testing
   - Test coverage MUST be > 80% for all modules

**Critical:** Invoke these skills via the Skill tool BEFORE writing any bash code. They contain essential patterns that prevent common pitfalls.

### BATS Testing Requirements

**Test Structure:**
```
tests/
├── unit/
│   ├── config.bats           # Test config loader
│   ├── issue.bats            # Test issue parser/writer
│   ├── context.bats          # Test context monitoring
│   └── dashboard.bats        # Test dashboard generator
├── integration/
│   ├── plan_mode.bats        # Test plan mode execution
│   ├── build_mode.bats       # Test build mode execution
│   └── auto_split.bats       # Test context splitting
├── e2e/
│   └── full_workflow.bats    # End-to-end scenarios
└── fixtures/
    ├── test_issues/          # Sample issue files
    ├── mock_config/          # Test .barfrc files
    └── mock_claude/          # Mock Claude CLI responses
```

**Testing Standards:**
- Every function MUST have at least 3 tests (happy path, error case, edge case)
- All error conditions MUST be tested
- All file operations MUST be tested with fixtures
- Integration tests MUST verify mode execution end-to-end
- E2E tests MUST validate complete workflows

**Test Execution:**
```bash
# Run all tests
bats tests/

# Run specific test suite
bats tests/unit/config.bats

# Run with coverage (requires bats-assert, bats-support)
bats --formatter tap tests/ | tee test-results.tap
```

## Implementation Phases

**IMPORTANT:** For each phase, write BATS tests FIRST (Test-Driven Development), then implement the functionality.

### Phase 0: CLI Foundation (BEFORE any functional code)

**Goal: Solid CLI UX before building features**

**Implementation:**
1. **Invoke bash-defensive-patterns skill** - Error handling patterns
2. **Invoke bash-linux skill** - Modern bash patterns
3. Create lib/core.sh - Dependency checks, bash version check
4. Create lib/errors.sh - Exit codes, die() function
5. Create lib/log.sh - Logging framework
6. Create lib/config.sh - Config loader with fail-fast validation
7. Create lib/output.sh - Progress feedback, spinners
8. Implement argument parsing with GNU-style flags (--issue=, --max=, etc.)
9. Implement --help, --version, per-command help
10. Implement strict mode validation (die on invalid mode)

**BATS Tests (REQUIRED - Write First):**
- **Invoke bats-testing-patterns skill** before writing tests
- tests/unit/errors.bats - Exit codes, die() behavior
- tests/unit/log.bats - Log levels, file output
- tests/unit/config.bats - Validation, fail-fast behavior
- tests/unit/cli.bats - Argument parsing, help text, mode validation
- Validate: `bats tests/unit/` passes 100%

**Completion Criteria:**
- ✅ `barf --help` shows comprehensive help
- ✅ `barf --version` shows version
- ✅ `barf invalid` dies with clear error
- ✅ Missing dependencies detected at startup
- ✅ Config validation fails fast on invalid values
- ✅ All unit tests pass

---

### Phase 1.1: Core Infrastructure (Foundation)

**Goal: Basic loop working with configuration**

**Implementation:**
1. **Invoke bash-defensive-patterns skill** - Set up error handling patterns
2. **Invoke bash-linux skill** - Set up modern bash patterns
3. Create .barfrc with all config values
4. Implement lib/config.sh - Configuration loader
5. Implement barf CLI script with argument parsing
6. Create basic loop mechanism (plan and build modes) in lib/loop.sh
7. Implement lib/issue.sh - Issue file parser (read/write YAML frontmatter)
8. Create PROMPT_plan.md and PROMPT_build.md templates

**BATS Tests (REQUIRED - Write First):**
- **Invoke bats-testing-patterns skill** before writing tests
- tests/unit/config.bats - Config loading, validation, defaults
- tests/unit/issue.bats - YAML parsing, content preservation
- tests/integration/cli.bats - Argument parsing, mode selection
- Validate: `bats tests/unit/` passes 100%

**Completion Criteria:**
- ✅ All unit tests pass
- ✅ Can run `barf plan 001` and it loads config, reads issue
- ✅ Test coverage > 80% for config.sh and issue.sh

### Phase 1.2: Progress Dashboard

**Goal: Visibility into project state**

**Implementation:**
1. Implement lib/dashboard.sh - Issue scanner and progress calculator
2. Add progress bar rendering (text-based)
3. Implement `barf status` command
4. Add dashboard update after each loop iteration

**BATS Tests (REQUIRED - Write First):**
- **Invoke bats-testing-patterns skill** before writing tests
- tests/unit/dashboard.bats - Scanning, parsing, calculations, rendering
- tests/integration/dashboard.bats - Multi-issue scenarios, state transitions
- tests/fixtures/test_issues/ - Create sample issues for testing
- Validate: `bats tests/unit/dashboard.bats` passes 100%

**Completion Criteria:**
- ✅ All dashboard tests pass
- ✅ `barf status` shows current project state correctly
- ✅ PROGRESS.md updates automatically
- ✅ Test coverage > 80% for dashboard.sh

### Phase 1.3: Context Monitoring & Auto-Split

**Goal: Handle large issues automatically**

**Implementation:**
1. Implement lib/context.sh - Token counting and threshold detection
2. Add auto-split logic (divide issue into sub-issues)
3. Implement sub-issue file creation (001-1.md, 001-2.md)
4. Update parent metadata (children array)
5. Implement escalation path (3x split → extended context model → progress notes)

**BATS Tests (REQUIRED - Write First):**
- **Invoke bats-testing-patterns skill** before writing tests
- tests/unit/context.bats - Token counting, threshold detection, split logic
- tests/integration/auto_split.bats - Full split workflow, escalation
- tests/fixtures/mock_claude/ - Mock Claude CLI responses
- Validate: `bats tests/integration/auto_split.bats` passes 100%

**Completion Criteria:**
- ✅ All context monitoring tests pass
- ✅ Large issue automatically splits and retries
- ✅ Escalation path works (3x → extended context model → progress notes)
- ✅ Test coverage > 80% for context.sh

### Phase 1.4: Integration & End-to-End Testing

**Goal: Complete workflow validation**

**Implementation:**
1. Create comprehensive test fixtures
2. Build E2E test scenarios
3. Add test documentation (TESTING.md)
4. Run full test suite and validate coverage

**BATS Tests (REQUIRED):**
- **Invoke bats-testing-patterns skill** before writing tests
- tests/e2e/full_workflow.bats - New feature from scratch
- tests/e2e/context_overflow.bats - Large issue handling
- tests/e2e/multi_issue.bats - Multiple concurrent issues
- Validate: `bats tests/` passes 100% (all tests)

**Completion Criteria:**
- ✅ All E2E tests pass
- ✅ Test coverage > 80% overall
- ✅ Full plan → build → complete cycle works
- ✅ Context overflow and auto-split validated
- ✅ Dashboard updates correctly verified
- ✅ TESTING.md documents all test patterns

## Critical Files

### Files to Create

**Main Scripts:**
1. **barf** (src/barf.sh) - Main executable script
2. **.barfrc.example** - Example configuration
3. **prompts/PROMPT_plan.md** - Planning mode prompt (based on Ralph)
4. **prompts/PROMPT_build.md** - Building mode prompt (based on Ralph)
5. **prompts/PROMPT_split.md** - Issue splitting prompt (for context overflow)

**Tier 1 Library Modules (no dependencies):**
6. **lib/core.sh** - Shared utilities, dependency checks, bash version check
7. **lib/config.sh** - Configuration loader with fail-fast validation
8. **lib/log.sh** - Logging framework (DEBUG/INFO/WARN/ERROR)
9. **lib/errors.sh** - Exit codes, die(), actionable error messages
10. **lib/plugins.sh** - Plugin discovery and registration
11. **lib/output.sh** - Progress feedback, spinners, iteration headers

**Tier 2 Library Modules (depend on Tier 1):**
12. **lib/issue.sh** - Issue parser, state machine validation, file locking
13. **lib/context.sh** - Context monitoring (NDJSON parsing), split orchestration
14. **lib/dashboard.sh** - Progress dashboard generator
15. **lib/agents.sh** - AGENTS.md bootstrap and management

**Library Modules (Three-Tier Architecture):**

```
Tier 1 (no dependencies):
├── lib/core.sh      - Shared utilities (parse_frontmatter, validate_issue_id)
├── lib/config.sh    - Configuration loader, validation, model selection
├── lib/log.sh       - Logging framework (DEBUG/INFO/WARN/ERROR)
├── lib/errors.sh    - Exit codes, die(), error messages
└── lib/plugins.sh   - Plugin discovery and registration

Tier 2 (depends on Tier 1 only):
├── lib/issue.sh     - Issue file parser/writer, auto-selection
├── lib/context.sh   - Context monitoring, jq parsing, split orchestration
└── lib/dashboard.sh - Progress dashboard generator

Tier 3 (depends on Tier 1 + 2):
└── barf             - Main script, CLI parsing, loop orchestration
```

**Test Suites (MANDATORY - BATS):**
16. **tests/unit/config.bats** - Config loader tests
12. **tests/unit/issue.bats** - Issue parser tests (KEY=VALUE format)
13. **tests/unit/context.bats** - Context monitoring tests
14. **tests/unit/dashboard.bats** - Dashboard generator tests
15. **tests/integration/plan_mode.bats** - Plan mode integration tests
16. **tests/integration/build_mode.bats** - Build mode integration tests
17. **tests/integration/auto_split.bats** - Context splitting tests
18. **tests/e2e/full_workflow.bats** - End-to-end workflow tests
19. **tests/fixtures/** - Test data and mocks
20. **tests/helpers/mock_claude.bash** - Claude CLI mock for testing

**Documentation:**
19. **README.md** - Usage documentation
20. **TESTING.md** - Testing guide and coverage report

### Files to Reference

1. **interview/in/ralph-playbook-main/files/loop.sh** - Ralph's loop implementation
2. **interview/in/ralph-playbook-main/files/PROMPT_plan.md** - Ralph's planning prompt
3. **interview/in/ralph-playbook-main/files/PROMPT_build.md** - Ralph's build prompt
4. **interview/in/00-overview.md** - Requirements specification

## Key Design Decisions

### 1. Bash Enforces Critical Operations (NOT Prompts)

**Decision:** Critical operations in bash, task work in prompts
**Rationale:**
- Ralph can trust prompts because it's simple
- Barf has critical requirements that MUST execute (context monitoring, dashboard, auto-split)
- Prompts could ignore instructions → wastes context
- Bash enforcement → saves context, guarantees execution
**Tradeoff:** More bash code, but mandatory operations can't be skipped

**What's in bash:**
- Context monitoring (parse Claude output)
- Auto-split logic (create sub-issues, update metadata)
- Dashboard generation (scan files, calculate progress, render markdown)
- State machine enforcement (validate transitions)
- Escalation handling (3x → extended context model → progress notes)

**What's in prompts (minimal):**
- Planning logic (gap analysis, prioritization)
- Building logic (implement, test, commit)
- References to issue ID and plan file

### 2. Single Issue File Format

**Decision:** Use issues/NNN.md for both requirements AND tracking
**Rationale:** Simpler than Ralph's specs/*.md separation. Everything in one place.
**Tradeoff:** Mixing concerns, but configurable folder path allows flexibility.

### 3. KEY=VALUE Frontmatter for Metadata

**Decision:** Store state machine and relationships in KEY=VALUE frontmatter (not YAML)
**Rationale:** Trivially parseable with bash regex, no external dependencies (yq), human-readable
**Format:**
```
---
id=001
title=My Issue
state=IN_PROGRESS
children=001-1,001-2
---
```
**Tradeoff:** Less expressive than YAML, but sufficient for our needs and zero parsing issues

### 4. Bash Implementation with Library Modules

**Decision:** Main barf script + lib/*.sh modules (config, issue, context, dashboard)
**Rationale:**
- Separation of concerns (each lib handles one responsibility)
- Testable (each lib has BATS test suite)
- Reusable functions across modes
**Skills to leverage:**
- `bash-defensive-patterns` - Production-grade error handling, safety checks
- `bash-linux` - Modern bash patterns, piping, command chaining
- `bats-testing-patterns` - Comprehensive test coverage for all shell functions

### 5. File-Based State

**Decision:** All state persists on disk (issues/*.md, PROGRESS.md, IMPLEMENTATION_PLAN.md)
**Rationale:** Same IPC pattern as Ralph - deterministic, versionable, recoverable
**Tradeoff:** No database means scanning files, but small projects scale fine

### 6. Auto-Split Strategy

**Decision:** 3 split attempts → Extended context model (configurable) → Human review
**Rationale:** Balances automation (cost-effective splits) with power (EXTENDED_CONTEXT_MODEL) and safety (human oversight)
**Tradeoff:** Could be more aggressive, but conservative approach prevents runaway splitting
**Key:** Claude decides HOW to split (semantic judgment), bash decides WHEN to split (deterministic threshold)

## Verification Plan

**ALL VERIFICATION MUST USE BATS AUTOMATED TESTS - No Manual Testing**

### Unit Testing (tests/unit/*.bats)

**tests/unit/config.bats:**
```bash
@test "config: loads valid .barfrc file" { ... }
@test "config: handles missing .barfrc with defaults" { ... }
@test "config: validates CONTEXT_THRESHOLD is numeric" { ... }
@test "config: exports all required variables" { ... }
```

**tests/unit/issue.bats:**
```bash
@test "issue: parses KEY=VALUE frontmatter correctly" { ... }
@test "issue: preserves markdown content when updating metadata" { ... }
@test "issue: handles missing frontmatter gracefully" { ... }
@test "issue: writes valid KEY=VALUE on metadata update" { ... }
@test "issue: auto-selects IN_PROGRESS leaf issue first" { ... }
@test "issue: auto-selects PLANNED issue if no IN_PROGRESS" { ... }
@test "issue: auto-selects NEW issue if no PLANNED" { ... }
@test "issue: errors when no issues available" { ... }
@test "issue: prioritizes sub-issues over sibling issues" { ... }
```

**tests/unit/context.bats:**
```bash
@test "context: detects when approaching threshold" { ... }
@test "context: tracks split count correctly" { ... }
@test "context: parses Claude CLI token output" { ... }
```

**tests/unit/dashboard.bats:**
```bash
@test "dashboard: scans all issues in directory" { ... }
@test "dashboard: calculates progress percentage correctly" { ... }
@test "dashboard: renders valid markdown table" { ... }
@test "dashboard: handles empty issues directory" { ... }
```

### Integration Testing (tests/integration/*.bats)

**tests/integration/plan_mode.bats:**
```bash
@test "plan: creates IMPLEMENTATION_PLAN.md from issue" { ... }
@test "plan: updates issue state to PLANNED" { ... }
@test "plan: loads correct PROMPT_plan.md template" { ... }
```

**tests/integration/build_mode.bats:**
```bash
@test "build: implements task from plan" { ... }
@test "build: runs validation commands" { ... }
@test "build: commits only when tests pass" { ... }
@test "build: updates PROGRESS.md after iteration" { ... }
```

**tests/integration/auto_split.bats:**
```bash
@test "split: creates sub-issues when context exceeded" { ... }
@test "split: updates parent metadata with children" { ... }
@test "split: escalates to extended context model after 3 splits" { ... }
@test "split: creates progress notes after max attempts" { ... }
```

### End-to-End Testing

**Scenario: New feature from scratch**

```bash
# 1. Create issue
cat > issues/001.md <<EOF
---
id: 001
title: Add hello world
state: NEW
---
# Add hello world
Create src/hello.sh that prints "Hello, world!"
EOF

# 2. Run plan mode
./barf plan 001
# Expected: IMPLEMENTATION_PLAN.md created, issue state → PLANNED

# 3. Run build mode
./barf build 001
# Expected: src/hello.sh created, tests pass, commit made, issue state → COMPLETED

# 4. Check dashboard
./barf status
# Expected: PROGRESS.md shows 001 as 100% complete
```

**Scenario: Context overflow and auto-split**

```bash
# 1. Create large issue
cat > issues/002.md <<EOF
---
id: 002
title: Huge refactor
state: NEW
---
# Huge refactor
[Very long requirements that will exceed context...]
EOF

# 2. Run build mode
./barf build 002
# Expected: Context detected, auto-splits to 002-1.md and 002-2.md

# 3. Verify sub-issues
ls issues/002*.md
# Expected: 002.md, 002-1.md, 002-2.md

# 4. Check parent metadata
head issues/002.md
# Expected: children=[002-1, 002-2], split_count=1
```

## Success Criteria

Phase 0 complete when:
- ✅ `barf --help` shows comprehensive help with examples
- ✅ `barf --version` shows version
- ✅ `barf invalid` dies with "Invalid mode 'invalid'. Valid modes: plan build status"
- ✅ Missing dependencies detected at startup with install instructions
- ✅ Bash version < 4 detected with install instructions
- ✅ Config validation fails fast on invalid values
- ✅ Logging framework working (DEBUG/INFO/WARN/ERROR)
- ✅ All Phase 0 BATS tests pass

Phase 1 complete when:

### Functional Requirements:
1. ✅ Configuration system working (.barfrc loaded)
2. ✅ Plan mode creates IMPLEMENTATION_PLAN.md from issue requirements
3. ✅ Build mode implements tasks and commits when tests pass
4. ✅ PROGRESS.md dashboard shows real-time project status
5. ✅ Context monitoring detects token limits
6. ✅ Auto-split creates sub-issues and retries
7. ✅ Escalation path works (3x split → extended context model → progress notes)
8. ✅ End-to-end: issue → plan → build → complete workflow functional

### Testing Requirements (MANDATORY):
9. ✅ All BATS unit tests pass (`bats tests/unit/`)
10. ✅ All BATS integration tests pass (`bats tests/integration/`)
11. ✅ All BATS E2E tests pass (`bats tests/e2e/`)
12. ✅ Test coverage > 80% for all modules (config, issue, context, dashboard, loop)
13. ✅ All bash skills invoked (bash-defensive-patterns, bash-linux, bats-testing-patterns)
14. ✅ TESTING.md documents test patterns and coverage

### Code Quality:
15. ✅ All scripts use `set -euo pipefail` (defensive patterns)
16. ✅ All functions have error handling (defensive patterns)
17. ✅ All file operations have safety checks (defensive patterns)
18. ✅ Code reviewed by code-reviewer subagent

## Dependencies

**Required (install before implementation):**

| Dependency | Purpose | Install |
|------------|---------|---------|
| bash >= 4.0 | Shell interpreter | System default |
| jq | JSON parsing for stream-json output | `apt install jq` / `brew install jq` |
| gettext | Provides `envsubst` for prompt variable expansion | `apt install gettext` / `brew install gettext` |
| bats-core | BATS testing framework | `apt install bats` / `brew install bats-core` |
| claude CLI >= 1.0 | Claude Code CLI | See Anthropic docs |

**Optional:**
| Dependency | Purpose | Install |
|------------|---------|---------|
| bats-assert | BATS assertion helpers | npm or git clone |
| bats-support | BATS support library | npm or git clone |

**Quick install (Debian/Ubuntu):**
```bash
sudo apt-get update && sudo apt-get install -y bash jq gettext bats
```

**Quick install (macOS):**
```bash
brew install bash jq gettext bats-core
```

## Future Enhancements (Phase 2+)

- **Refinement mode** - Pre-planning clarity check
- **Audit mode** - Post-build code review and compliance
- **MCP integration** - Tools for specialized operations
- **Web dashboard** - HTML interface for PROGRESS.md
- **Parallel issue processing** - Build multiple issues concurrently
- **Smart task selection** - ML-based prioritization
- **Notification system** - Alert when stuck or complete
