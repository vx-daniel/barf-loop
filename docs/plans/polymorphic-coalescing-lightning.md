# Hook Suite for barf Development Workflow

## Context

The barf project has no active hooks despite having the hook-development skill installed. Three high-value hooks would immediately improve the development workflow: (1) a Stop hook that enforces tests pass before Claude declares work done, (2) a PreToolUse Bash guard that blocks destructive git operations, and (3) a SessionStart hook that loads project context into Claude's awareness. Together they close the "trust but don't verify" gap in the current workflow.

These hooks fire WITHIN Claude Code sessions — when you use Claude Code to work on barf itself. They catch Claude's actions (Bash calls, file edits, session completions).

---

## Files to Create

```
.claude/
├── settings.json              # Hook configuration (committed, project-wide)
└── hooks/
    ├── stop-test-enforcer.sh  # Stop: block if unit tests fail
    ├── preuse-bash-guard.sh   # PreToolUse(Bash): block destructive git ops
    └── session-start-context.sh  # SessionStart: load project context
```

---

## Hook 1: Stop — Test Enforcer

**Purpose:** When Claude finishes a task and prepares to stop, run unit tests. If any fail, Claude must continue and fix them.

**File:** `.claude/hooks/stop-test-enforcer.sh`

```bash
#!/usr/bin/env bash
set -euo pipefail

# Read hook input (not needed but consume stdin)
input=$(cat)

cd "${CLAUDE_PROJECT_DIR}"

# Only enforce if unit tests directory exists
if [[ ! -d "tests/unit" ]]; then
  exit 0
fi

# Run unit tests, capture output
if output=$(bats tests/unit/*.bats 2>&1); then
  # Tests passed
  printf '{"decision":"approve","reason":"All unit tests pass"}\n'
  exit 0
else
  # Tests failed - block Claude from stopping
  printf '{"decision":"block","reason":"Unit tests failing - fix before finishing:\n%s"}\n' \
    "$(printf '%s' "$output" | head -30)"
  exit 2
fi
```

**Configuration:**
```json
{
  "matcher": "*",
  "hooks": [{
    "type": "command",
    "command": "bash ${CLAUDE_PROJECT_DIR}/.claude/hooks/stop-test-enforcer.sh",
    "timeout": 60
  }]
}
```

---

## Hook 2: PreToolUse — Bash Guard

**Purpose:** Intercept Bash tool calls and block destructive operations before they execute.

**File:** `.claude/hooks/preuse-bash-guard.sh`

**Blocks outright (exit 2, deny):**
- `git push --force` / `git push -f`
- `git reset --hard`
- `git clean -f` / `git clean -fd`
- `rm -rf` targeting home or root (`~/`, `/`)

**Asks (exit 2, ask):**
- `git push` to remote (without force — just requires confirmation)
- `git rebase`

**Allows everything else (exit 0).**

```bash
#!/usr/bin/env bash
set -euo pipefail

input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // ""')

# Destructive git operations — deny
if printf '%s' "$cmd" | grep -qE 'git\s+push\s+.*(-f|--force)'; then
  printf '{"decision":"deny","reason":"Force push blocked. Use a PR or ask explicitly."}\n' >&2
  exit 2
fi

if printf '%s' "$cmd" | grep -qE 'git\s+reset\s+--hard'; then
  printf '{"decision":"deny","reason":"git reset --hard blocked. Use --soft or --mixed to preserve work."}\n' >&2
  exit 2
fi

if printf '%s' "$cmd" | grep -qE 'git\s+clean\s+-[a-z]*f'; then
  printf '{"decision":"deny","reason":"git clean -f blocked. Manually verify what would be deleted first."}\n' >&2
  exit 2
fi

# Dangerous rm patterns — deny
if printf '%s' "$cmd" | grep -qE 'rm\s+-rf?\s+(~/|/\s|/home|/usr|/etc|/var)'; then
  printf '{"decision":"deny","reason":"Destructive rm blocked. Too broad a path."}\n' >&2
  exit 2
fi

# Remote push (non-force) — ask
if printf '%s' "$cmd" | grep -qE 'git\s+push\s+\w'; then
  printf '{"decision":"ask","reason":"Pushing to remote. Confirm this is intentional."}\n' >&2
  exit 2
fi

# Allow everything else
exit 0
```

**Configuration:**
```json
{
  "matcher": "Bash",
  "hooks": [{
    "type": "command",
    "command": "bash ${CLAUDE_PROJECT_DIR}/.claude/hooks/preuse-bash-guard.sh",
    "timeout": 10
  }]
}
```

---

## Hook 3: SessionStart — Context Loader

**Purpose:** At session start, detect barf project context and set environment variables Claude can use. Outputs a summary of issue states if barf is available.

**File:** `.claude/hooks/session-start-context.sh`

```bash
#!/usr/bin/env bash
set -euo pipefail

cd "${CLAUDE_PROJECT_DIR}"

# Write env vars for the session
{
  echo "export BARF_PROJECT=true"
  echo "export TEST_CMD='bats tests/unit/*.bats'"
  echo "export LINT_CMD='shellcheck src/barf src/lib/*.sh'"
} >> "${CLAUDE_ENV_FILE}"

# Count test files for context
unit_count=$(find tests/unit -name "*.bats" 2>/dev/null | wc -l | tr -d ' ')
issue_count=$(find issues 2>/dev/null -name "*.md" | wc -l | tr -d ' ')

# Output as system message
cat <<EOF
Barf project context:
- Unit test files: ${unit_count} (run with: bats tests/unit/*.bats)
- Lint: shellcheck src/barf src/lib/*.sh
- Issues tracked: ${issue_count}
- Main script: src/barf ($(wc -l < src/barf) lines)
EOF
```

**Configuration:**
```json
{
  "matcher": "*",
  "hooks": [{
    "type": "command",
    "command": "bash ${CLAUDE_PROJECT_DIR}/.claude/hooks/session-start-context.sh",
    "timeout": 10
  }]
}
```

---

## Full settings.json

```json
{
  "Stop": [
    {
      "matcher": "*",
      "hooks": [
        {
          "type": "command",
          "command": "bash ${CLAUDE_PROJECT_DIR}/.claude/hooks/stop-test-enforcer.sh",
          "timeout": 60
        }
      ]
    }
  ],
  "PreToolUse": [
    {
      "matcher": "Bash",
      "hooks": [
        {
          "type": "command",
          "command": "bash ${CLAUDE_PROJECT_DIR}/.claude/hooks/preuse-bash-guard.sh",
          "timeout": 10
        }
      ]
    }
  ],
  "SessionStart": [
    {
      "matcher": "*",
      "hooks": [
        {
          "type": "command",
          "command": "bash ${CLAUDE_PROJECT_DIR}/.claude/hooks/session-start-context.sh",
          "timeout": 10
        }
      ]
    }
  ]
}
```

**Note:** Merge with existing permissions in `.claude/settings.local.json`. The `settings.json` is for committed, project-wide config. `settings.local.json` remains for personal permission overrides.

---

## Verification

```bash
# Validate hook scripts exist and are executable
ls -la .claude/hooks/

# Test the stop hook directly (simulating a failed test scenario)
echo '{}' | bash .claude/hooks/stop-test-enforcer.sh
echo "Exit: $?"

# Test the bash guard
echo '{"tool_input":{"command":"git push --force origin main"}}' | \
  bash .claude/hooks/preuse-bash-guard.sh
# Should output: deny decision, exit 2

echo '{"tool_input":{"command":"git status"}}' | \
  bash .claude/hooks/preuse-bash-guard.sh
# Should exit 0

# Test session start (check CLAUDE_ENV_FILE output)
CLAUDE_ENV_FILE=/tmp/test-env.sh bash .claude/hooks/session-start-context.sh
cat /tmp/test-env.sh

# Use the project's hook testing utility
bash .claude/skills/hook-development/scripts/test-hook.sh \
  .claude/hooks/stop-test-enforcer.sh Stop

# Validate hooks.json if created as plugin
# bash .claude/skills/hook-development/scripts/validate-hook-schema.sh .claude/settings.json

# After restart, confirm hooks loaded
# claude --debug (look for "hook registered" messages)
```

---

## Critical reference files

- `.claude/skills/hook-development/examples/validate-bash.sh` — bash guard pattern to follow
- `.claude/skills/hook-development/examples/load-context.sh` — session start pattern to follow
- `.claude/skills/hook-development/scripts/test-hook.sh` — use this to test each hook before deploying
- `run_tests.sh` — test runner wrapper (use `bats tests/unit/*.bats` directly in hook for speed)
