# Context Manager Review: Barf Implementation Plan

**Reviewer**: Context Manager Specialist
**Date**: 2026-02-04
**Overall Assessment**: 7/10 Architecture, 4/10 Implementation, 5/10 Completeness

---

## Executive Summary

**STRONG foundation with CRITICAL gaps in reactive detection and state synchronization.**

The plan demonstrates solid understanding of context preservation via subagents and proper separation of bash enforcement vs prompt responsibilities. However, the reactive-only monitoring approach creates unnecessary waste and potential failure modes. State management across iterations has significant gaps.

---

## 1. Context Monitoring Approach (jq parsing)

### Critical Issue: Incorrect jq Parsing Logic

```bash
# Lines 365-370 - WRONG
ctx_size=$(jq -s '
    map(select(.parent_tool_use_id == null and .message.usage))
    | last
    | .message.usage
    | (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0)
' "$log_file")
```

**Problems:**
1. `stream-json` format produces NDJSON (newline-delimited), not a JSON array
2. Using `-s` (slurp) loads entire file into memory - defeats streaming purpose
3. Structure assumption may be wrong - need to verify actual Claude CLI output format
4. No error handling for malformed JSON or missing fields

**Correct Approach:**

```bash
context_parse_output() {
    local log_file="$1"
    local issue_id="$2"

    # Verify log file exists and is non-empty
    [[ ! -f "$log_file" ]] && { warn "Log file missing: $log_file"; return 1; }
    [[ ! -s "$log_file" ]] && { warn "Log file empty: $log_file"; return 1; }

    # Parse NDJSON stream for usage events (not slurped)
    local ctx_size
    ctx_size=$(grep -v '^$' "$log_file" | \
        jq -r 'select(.type == "message_stop" and .message.usage != null)
               | .message.usage
               | (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0)' | \
        tail -1)

    # Validate result is numeric
    if [[ ! "$ctx_size" =~ ^[0-9]+$ ]]; then
        warn "Failed to parse context size from $log_file"
        echo "0" > ".barf_context_${issue_id}_error"
        return 1
    fi

    echo "$ctx_size" > ".barf_context_${issue_id}"
    date +%s > ".barf_context_${issue_id}_timestamp"
}
```

---

## 2. Context Preservation via Subagents

### Strengths
- Clear rationale (lines 564-582): Excellent explanation
- Correct allocation: 500+ for searches, 1 for tests, Opus for complex reasoning
- Proper separation: Main agent = orchestration, subagents = heavy lifting

### Gap: Missing Subagent Context Accounting

The plan assumes subagent contexts are "free" but doesn't address:
- What if a subagent itself hits context limits?
- How do we monitor aggregate context across 500+ subagents?
- What's the memory/cost profile?

---

## 3. Auto-Split Logic

### Critical Issue: Reactive Detection Wastes Iterations

Detection happens AFTER overflow:
```bash
if context_exceeded "$ISSUE_ID"; then
    handle_context_overflow "$ISSUE_ID"
    continue
fi
```

By the time we detect, we've already wasted an entire iteration, consumed tokens, potentially lost partial work.

### Recommendation: Add Proactive Estimation

```bash
context_estimate_required() {
    local issue_id="$1"
    local issue_file="issues/${issue_id}.md"

    # Estimate tokens needed based on:
    local issue_tokens=$(wc -w < "$issue_file" | awk '{print $1 * 1.3}')
    local prev_tokens=0
    [[ -f ".barf_context_${issue_id}" ]] && prev_tokens=$(cat ".barf_context_${issue_id}")
    local plan_tokens=0
    [[ -f "IMPLEMENTATION_PLAN.md" ]] && plan_tokens=$(wc -w < "IMPLEMENTATION_PLAN.md" | awk '{print $1 * 1.3}')

    # Total with 20% safety margin
    echo $(( (issue_tokens + prev_tokens + plan_tokens) * 120 / 100 ))
}

# Check BEFORE running Claude
estimated_tokens=$(context_estimate_required "$ISSUE_ID")
if [[ $estimated_tokens -gt $CONTEXT_THRESHOLD ]]; then
    warn "Issue $ISSUE_ID estimated at ${estimated_tokens} tokens"
    handle_context_overflow "$ISSUE_ID"
    continue
fi
```

---

## 4. State Synchronization

### Critical Issue: No Atomic State Updates

Race conditions if:
- Multiple barf instances run concurrently
- Crash occurs between state update and dashboard generation
- File system operations fail partway through

### Recommendation: File Locking

```bash
issue_lock() {
    local issue_id="$1"
    local lockfile=".barf_lock_${issue_id}"
    local timeout=30

    while [[ -f "$lockfile" ]] && [[ $timeout -gt 0 ]]; do
        sleep 1
        timeout=$((timeout - 1))
    done

    [[ $timeout -eq 0 ]] && die "Failed to acquire lock for issue $issue_id"

    echo $$ > "$lockfile"
    trap "rm -f '$lockfile'" EXIT
}
```

### Critical Issue: Missing State Machine Validation

Nothing prevents invalid transitions like:
- NEW -> COMPLETED (skipping planning)
- COMPLETED -> IN_PROGRESS (regression)

```bash
declare -A VALID_TRANSITIONS
VALID_TRANSITIONS=(
    ["NEW"]="PLANNED INTERVIEWED"
    ["INTERVIEWED"]="PLANNED"
    ["PLANNED"]="IN_PROGRESS SPLIT STUCK"
    ["IN_PROGRESS"]="COMPLETED STUCK SPLIT"
    ["STUCK"]="PLANNED SPLIT"
    ["SPLIT"]="COMPLETED"
    ["COMPLETED"]=""
)

state_can_transition() {
    local from="$1" to="$2"
    [[ " ${VALID_TRANSITIONS[$from]} " =~ " $to " ]]
}
```

---

## 5. Additional Gaps

### Gap 1: No Context Budget Management
Missing:
- Total cost across all contexts
- Budget limits per issue/project
- Cost estimation before iteration

### Gap 2: No Context Pruning Strategy
Over time, context files accumulate with no cleanup.

### Gap 3: No Context Visibility/Debugging Tools
If context management fails, how do we debug?

```bash
# New command: barf context <issue_id>
barf_context_report() {
    local issue_id="$1"
    echo "=== Context Report for Issue $issue_id ==="
    echo "Current Size: $(cat .barf_context_${issue_id} 2>/dev/null || echo 'unknown') tokens"
    echo "Threshold: ${CONTEXT_THRESHOLD}"
    echo "Split Count: $(issue_get_metadata "$issue_id" "split_count")"
}
```

---

## Summary of Recommendations

### MUST FIX (Blocking):
1. **Fix jq parsing** - Current logic is wrong for NDJSON stream format
2. **Add proactive estimation** - Avoid wasting iterations
3. **Implement atomic state updates** - Prevent corruption
4. **Add state machine validation** - Enforce valid transitions

### SHOULD FIX:
5. Add split validation (semantic checks, not just file count)
6. Add subagent monitoring
7. Add context budget management
8. Add transaction support

### NICE TO HAVE:
9. Context pruning
10. Debugging tools
11. Trend analysis

---

## Verdict

**Architecture: 7/10** - Solid foundation, bash enforcement correct, subagent strategy sound
**Implementation: 4/10** - Critical bugs in jq parsing, missing proactive detection
**Completeness: 5/10** - Missing budget management, debugging tools, atomic transactions

**NEEDS SIGNIFICANT WORK before Phase 1.3 implementation.**
