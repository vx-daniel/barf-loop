# PreToolUse Hook for Tool Approval — Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Add a PreToolUse hook that denies unapproved Bash commands with actionable reasons, so Claude adapts instead of retrying blindly.

**Architecture:** Layer 2 (PreToolUse hook) sits between Layer 1 (`--allowedTools` fast-path) and Layer 3 (stream monitor safety net). Generated at runtime — temp hook script + settings.json written before each `claude -p`, cleaned up after. Only gates Bash tools; all others pass through.

**Tech Stack:** Bash, jq, bats (testing)

---

### Task 1: Add `setup_pretooluse_hook()` to context.sh

**Files:**
- Modify: `src/lib/context.sh` (append after `context_monitor_stream` function, ~line 206)

**Step 1: Write the failing test**

Add to `tests/unit/tool_approval.bats`:

```bash
# === PreToolUse hook generation ===

@test "setup_pretooluse_hook creates executable hook script" {
    cd "$TEST_TMPDIR"
    mkdir -p .logs .claude

    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$LOG_FILE'
        source '$LIB_DIR/output.sh'
        source '$LIB_DIR/config.sh'
        source '$LIB_DIR/core.sh'
        source '$LIB_DIR/issue.sh'
        source '$LIB_DIR/context.sh'
        cd '$TEST_TMPDIR'
        setup_pretooluse_hook
    "
    [ "$status" -eq 0 ]

    # Hook script should exist and be executable
    local hook_script
    hook_script=$(cat "$TEST_TMPDIR/.logs/.hook_script_path" 2>/dev/null || echo "")
    [ -n "$hook_script" ]
    [ -x "$hook_script" ]
}
```

**Step 2: Run test to verify it fails**

Run: `bats tests/unit/tool_approval.bats --filter "setup_pretooluse_hook creates executable"`
Expected: FAIL — function not defined

**Step 3: Write minimal implementation**

Append to `src/lib/context.sh` after `context_monitor_stream()` (after line 206):

```bash
# Setup PreToolUse hook for headless tool approval
#
# Generates a temporary hook script that denies unapproved Bash commands
# with actionable feedback to Claude. Merges hook config into .claude/settings.json.
#
# Layer 2 in the approval chain:
#   Layer 1: --allowedTools (fast-path for known commands)
#   Layer 2: PreToolUse hook (denies unknown Bash with reason)
#   Layer 3: Stream monitor (fail-fast safety net)
#
# Side effects:
#   - Creates temp hook script (path written to .logs/.hook_script_path)
#   - Backs up .claude/settings.json to .claude/settings.json.barf-backup
#   - Writes/merges .claude/settings.json with hook config
#
# Returns: 0 on success, 1 on failure
#
setup_pretooluse_hook() {
    local hook_script
    hook_script=$(mktemp "${TMPDIR:-/tmp}/barf-hook-XXXXXXXXXX.sh")

    cat > "${hook_script}" <<'HOOKEOF'
#!/usr/bin/env bash
set -euo pipefail
INPUT=$(cat)
TOOL=$(echo "$INPUT" | jq -r '.tool_name')

# Only gate Bash — other tools pass through
if [[ "$TOOL" != "Bash" ]]; then
    echo '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow"}}'
    exit 0
fi

COMMAND=$(echo "$INPUT" | jq -r '.tool_input.command // empty')

# Deny with actionable message
jq -n --arg cmd "$COMMAND" '{
    hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason: ("Command not pre-approved for headless execution: " + $cmd + ". Add to .barfrc ALLOWED_BASH_PATTERNS or use a different approach that does not require this command.")
    }
}'
exit 0
HOOKEOF

    chmod +x "${hook_script}"

    # Record path for cleanup
    echo "${hook_script}" > ".logs/.hook_script_path"

    # Build settings.json with hook config
    local settings_dir=".claude"
    local settings_file="${settings_dir}/settings.json"
    mkdir -p "${settings_dir}"

    # Backup existing settings.json
    if [[ -f "${settings_file}" ]]; then
        cp "${settings_file}" "${settings_file}.barf-backup"
        log_debug "Backed up ${settings_file}"
    fi

    # Build hook config
    local hook_config
    hook_config=$(jq -n --arg script "${hook_script}" '{
        hooks: {
            PreToolUse: [{
                matcher: "Bash",
                hooks: [{type: "command", command: $script}]
            }]
        }
    }')

    # Merge with existing or write fresh
    if [[ -f "${settings_file}" ]]; then
        local merged
        merged=$(jq --argjson hook_config "${hook_config}" '. * $hook_config' "${settings_file}")
        echo "${merged}" > "${settings_file}"
    else
        echo "${hook_config}" > "${settings_file}"
    fi

    log_debug "PreToolUse hook installed: ${hook_script}"
    return 0
}
```

**Step 4: Run test to verify it passes**

Run: `bats tests/unit/tool_approval.bats --filter "setup_pretooluse_hook creates executable"`
Expected: PASS

**Step 5: Commit**

```bash
git add src/lib/context.sh tests/unit/tool_approval.bats
git commit -m "feat: add setup_pretooluse_hook() for headless tool approval"
```

---

### Task 2: Add `cleanup_pretooluse_hook()` to context.sh

**Files:**
- Modify: `src/lib/context.sh` (append after `setup_pretooluse_hook`)

**Step 1: Write the failing test**

Add to `tests/unit/tool_approval.bats`:

```bash
@test "cleanup_pretooluse_hook restores original settings.json" {
    cd "$TEST_TMPDIR"
    mkdir -p .logs .claude

    # Create original settings.json with existing content
    echo '{"permissions":{"allow":["Bash(bats:*)"]}}' > .claude/settings.json

    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$LOG_FILE'
        source '$LIB_DIR/output.sh'
        source '$LIB_DIR/config.sh'
        source '$LIB_DIR/core.sh'
        source '$LIB_DIR/issue.sh'
        source '$LIB_DIR/context.sh'
        cd '$TEST_TMPDIR'
        setup_pretooluse_hook
        cleanup_pretooluse_hook
    "
    [ "$status" -eq 0 ]

    # Original settings should be restored
    [[ "$(jq -r '.permissions.allow[0]' .claude/settings.json)" == 'Bash(bats:*)' ]]

    # No hooks key should remain
    [[ "$(jq -r '.hooks // empty' .claude/settings.json)" == "" ]]

    # No backup file should remain
    [[ ! -f .claude/settings.json.barf-backup ]]
}

@test "cleanup_pretooluse_hook removes settings.json when none existed before" {
    cd "$TEST_TMPDIR"
    mkdir -p .logs .claude

    # No pre-existing settings.json
    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$LOG_FILE'
        source '$LIB_DIR/output.sh'
        source '$LIB_DIR/config.sh'
        source '$LIB_DIR/core.sh'
        source '$LIB_DIR/issue.sh'
        source '$LIB_DIR/context.sh'
        cd '$TEST_TMPDIR'
        setup_pretooluse_hook
        cleanup_pretooluse_hook
    "
    [ "$status" -eq 0 ]

    # settings.json should be gone
    [[ ! -f .claude/settings.json ]]
}

@test "cleanup_pretooluse_hook removes temp hook script" {
    cd "$TEST_TMPDIR"
    mkdir -p .logs .claude

    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$LOG_FILE'
        source '$LIB_DIR/output.sh'
        source '$LIB_DIR/config.sh'
        source '$LIB_DIR/core.sh'
        source '$LIB_DIR/issue.sh'
        source '$LIB_DIR/context.sh'
        cd '$TEST_TMPDIR'
        setup_pretooluse_hook
        cat .logs/.hook_script_path
    "
    [ "$status" -eq 0 ]
    local hook_path="$output"

    # Now cleanup
    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$LOG_FILE'
        source '$LIB_DIR/output.sh'
        source '$LIB_DIR/config.sh'
        source '$LIB_DIR/core.sh'
        source '$LIB_DIR/issue.sh'
        source '$LIB_DIR/context.sh'
        cd '$TEST_TMPDIR'
        cleanup_pretooluse_hook
    "
    [ "$status" -eq 0 ]

    # Hook script should be gone
    [[ ! -f "$hook_path" ]]
    # Tracking file should be gone
    [[ ! -f .logs/.hook_script_path ]]
}
```

**Step 2: Run test to verify it fails**

Run: `bats tests/unit/tool_approval.bats --filter "cleanup_pretooluse_hook"`
Expected: FAIL — function not defined

**Step 3: Write minimal implementation**

Append to `src/lib/context.sh` after `setup_pretooluse_hook()`:

```bash
# Cleanup PreToolUse hook after Claude execution
#
# Restores original .claude/settings.json (or removes if none existed).
# Removes the temporary hook script.
#
# Safe to call multiple times (idempotent).
#
# Side effects:
#   - Restores .claude/settings.json from backup (or deletes it)
#   - Removes temp hook script
#   - Removes .logs/.hook_script_path tracking file
#
cleanup_pretooluse_hook() {
    local settings_file=".claude/settings.json"
    local backup_file="${settings_file}.barf-backup"

    # Restore original settings.json
    if [[ -f "${backup_file}" ]]; then
        mv "${backup_file}" "${settings_file}"
        log_debug "Restored ${settings_file} from backup"
    elif [[ -f "${settings_file}" ]]; then
        # No backup means we created it — remove
        rm -f "${settings_file}"
        log_debug "Removed generated ${settings_file}"
    fi

    # Remove hook script
    if [[ -f ".logs/.hook_script_path" ]]; then
        local hook_script
        hook_script=$(<".logs/.hook_script_path")
        rm -f "${hook_script}"
        rm -f ".logs/.hook_script_path"
        log_debug "Removed hook script: ${hook_script}"
    fi
}
```

**Step 4: Run test to verify it passes**

Run: `bats tests/unit/tool_approval.bats --filter "cleanup_pretooluse_hook"`
Expected: PASS

**Step 5: Commit**

```bash
git add src/lib/context.sh tests/unit/tool_approval.bats
git commit -m "feat: add cleanup_pretooluse_hook() for safe teardown"
```

---

### Task 3: Test hook script behavior (allow/deny logic)

**Files:**
- Modify: `tests/unit/tool_approval.bats`

**Step 1: Write tests for hook script behavior**

Add to `tests/unit/tool_approval.bats`:

```bash
# === Hook script behavior ===

@test "hook script allows non-Bash tools" {
    cd "$TEST_TMPDIR"
    mkdir -p .logs .claude

    bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$LOG_FILE'
        source '$LIB_DIR/output.sh'
        source '$LIB_DIR/config.sh'
        source '$LIB_DIR/core.sh'
        source '$LIB_DIR/issue.sh'
        source '$LIB_DIR/context.sh'
        cd '$TEST_TMPDIR'
        setup_pretooluse_hook
    "

    local hook_script
    hook_script=$(<"$TEST_TMPDIR/.logs/.hook_script_path")

    # Simulate a Read tool call
    local result
    result=$(echo '{"tool_name":"Read","tool_input":{"file_path":"/tmp/test.txt"}}' | "$hook_script")

    [[ "$(echo "$result" | jq -r '.hookSpecificOutput.permissionDecision')" == "allow" ]]
}

@test "hook script denies Bash with command in reason" {
    cd "$TEST_TMPDIR"
    mkdir -p .logs .claude

    bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$LOG_FILE'
        source '$LIB_DIR/output.sh'
        source '$LIB_DIR/config.sh'
        source '$LIB_DIR/core.sh'
        source '$LIB_DIR/issue.sh'
        source '$LIB_DIR/context.sh'
        cd '$TEST_TMPDIR'
        setup_pretooluse_hook
    "

    local hook_script
    hook_script=$(<"$TEST_TMPDIR/.logs/.hook_script_path")

    # Simulate a Bash tool call
    local result
    result=$(echo '{"tool_name":"Bash","tool_input":{"command":"psql -h localhost"}}' | "$hook_script")

    [[ "$(echo "$result" | jq -r '.hookSpecificOutput.permissionDecision')" == "deny" ]]
    [[ "$(echo "$result" | jq -r '.hookSpecificOutput.permissionDecisionReason')" == *"psql -h localhost"* ]]
    [[ "$(echo "$result" | jq -r '.hookSpecificOutput.permissionDecisionReason')" == *"ALLOWED_BASH_PATTERNS"* ]]
}

@test "hook script exits 0 on both allow and deny" {
    cd "$TEST_TMPDIR"
    mkdir -p .logs .claude

    bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$LOG_FILE'
        source '$LIB_DIR/output.sh'
        source '$LIB_DIR/config.sh'
        source '$LIB_DIR/core.sh'
        source '$LIB_DIR/issue.sh'
        source '$LIB_DIR/context.sh'
        cd '$TEST_TMPDIR'
        setup_pretooluse_hook
    "

    local hook_script
    hook_script=$(<"$TEST_TMPDIR/.logs/.hook_script_path")

    # Allow path
    echo '{"tool_name":"Read","tool_input":{}}' | "$hook_script" > /dev/null
    [ $? -eq 0 ]

    # Deny path
    echo '{"tool_name":"Bash","tool_input":{"command":"rm -rf /"}}' | "$hook_script" > /dev/null
    [ $? -eq 0 ]
}
```

**Step 2: Run tests**

Run: `bats tests/unit/tool_approval.bats --filter "hook script"`
Expected: PASS (implementation already exists from Task 1)

**Step 3: Commit**

```bash
git add tests/unit/tool_approval.bats
git commit -m "test: add hook script behavior tests (allow/deny)"
```

---

### Task 4: Test settings.json merge preserves existing keys

**Files:**
- Modify: `tests/unit/tool_approval.bats`

**Step 1: Write the test**

Add to `tests/unit/tool_approval.bats`:

```bash
@test "setup_pretooluse_hook merges with existing settings.json" {
    cd "$TEST_TMPDIR"
    mkdir -p .logs .claude

    # Pre-existing settings with permissions
    echo '{"permissions":{"allow":["Bash(bats:*)"]},"plansDirectory":"plans"}' > .claude/settings.json

    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$LOG_FILE'
        source '$LIB_DIR/output.sh'
        source '$LIB_DIR/config.sh'
        source '$LIB_DIR/core.sh'
        source '$LIB_DIR/issue.sh'
        source '$LIB_DIR/context.sh'
        cd '$TEST_TMPDIR'
        setup_pretooluse_hook
    "
    [ "$status" -eq 0 ]

    # Original keys preserved
    [[ "$(jq -r '.permissions.allow[0]' .claude/settings.json)" == 'Bash(bats:*)' ]]
    [[ "$(jq -r '.plansDirectory' .claude/settings.json)" == 'plans' ]]

    # Hook config added
    [[ "$(jq -r '.hooks.PreToolUse[0].matcher' .claude/settings.json)" == 'Bash' ]]

    # Backup exists
    [[ -f .claude/settings.json.barf-backup ]]
}
```

**Step 2: Run test**

Run: `bats tests/unit/tool_approval.bats --filter "merges with existing"`
Expected: PASS (merge logic already in Task 1 implementation)

**Step 3: Commit**

```bash
git add tests/unit/tool_approval.bats
git commit -m "test: verify settings.json merge preserves existing keys"
```

---

### Task 5: Integrate hook into `run_claude_iteration()` in src/barf

**Files:**
- Modify: `src/barf:232-370` (`run_claude_iteration` function)

**Step 1: Write the failing test**

This is an integration-level change. Add to `tests/unit/tool_approval.bats`:

```bash
@test "cleanup_pretooluse_hook is idempotent" {
    cd "$TEST_TMPDIR"
    mkdir -p .logs .claude

    run bash -c "
        source '$LIB_DIR/errors.sh'
        source '$LIB_DIR/log.sh'
        export LOG_FILE='$LOG_FILE'
        source '$LIB_DIR/output.sh'
        source '$LIB_DIR/config.sh'
        source '$LIB_DIR/core.sh'
        source '$LIB_DIR/issue.sh'
        source '$LIB_DIR/context.sh'
        cd '$TEST_TMPDIR'
        # Call cleanup without prior setup — should not error
        cleanup_pretooluse_hook
        cleanup_pretooluse_hook
    "
    [ "$status" -eq 0 ]
}
```

**Step 2: Run test to verify it passes (idempotent)**

Run: `bats tests/unit/tool_approval.bats --filter "idempotent"`
Expected: PASS

**Step 3: Integrate into `run_claude_iteration()` in `src/barf`**

In `run_claude_iteration()`, add setup before Claude invocation and cleanup after.

Before the claude command (after `--allowedTools` building, ~line 275):

```bash
    # Install PreToolUse hook for unapproved Bash denial with reasons
    setup_pretooluse_hook
```

Add cleanup trap right after (replacing the existing `claude_pid_file` trap):

```bash
    # Intentional: capture $claude_pid_file at definition time
    # shellcheck disable=SC2064
    trap "rm -f '${claude_pid_file}'; cleanup_pretooluse_hook" RETURN
```

**Step 4: Run full test suite**

Run: `bats tests/unit/tool_approval.bats`
Expected: All tests PASS

**Step 5: Commit**

```bash
git add src/barf tests/unit/tool_approval.bats
git commit -m "feat: integrate PreToolUse hook into run_claude_iteration()"
```

---

### Task 6: Run full test suite and verify

**Files:**
- All test files

**Step 1: Run all tool_approval tests**

Run: `bats tests/unit/tool_approval.bats -v`
Expected: All tests PASS

**Step 2: Run all unit tests to check for regressions**

Run: `bats tests/unit/ -v`
Expected: All tests PASS

**Step 3: Commit any fixes if needed**

---

### Task 7: Update .barfrc.example documentation

**Files:**
- Modify: `.barfrc.example:54-59` (Tool Approval section)

**Step 1: Update the Tool Approval section**

Replace the Tool Approval section in `.barfrc.example`:

```bash
# ==================== Tool Approval ====================
# Barf uses a 3-layer approval system for Bash commands in headless mode:
#
# Layer 1: --allowedTools (fast-path, auto-approved)
#   TEST_COMMAND, LINT_COMMAND, TYPE_CHECK_COMMAND are auto-approved.
#   Add extra commands via ALLOWED_BASH_PATTERNS (comma-separated).
#
# Layer 2: PreToolUse hook (generated at runtime)
#   Any Bash command NOT in Layer 1 gets denied with an actionable
#   message telling Claude to use a different approach or suggesting
#   you add the command to ALLOWED_BASH_PATTERNS.
#
# Layer 3: Stream monitor (safety net)
#   If a denial somehow reaches the stream, barf kills Claude
#   immediately to prevent token-wasting retry loops.
#
# ALLOWED_BASH_PATTERNS="pnpm exec vitest,pnpm run build"
```

**Step 2: Commit**

```bash
git add .barfrc.example
git commit -m "docs: update .barfrc.example with 3-layer approval docs"
```
