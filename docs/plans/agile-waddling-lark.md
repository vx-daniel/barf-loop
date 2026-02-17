# 28 - Tool Approval Detection & Pre-Approval

## Context

When barf runs Claude in `--permission-mode acceptEdits`, only file operations (Read/Write/Edit/Glob/Grep) are auto-approved. **Bash commands still require user approval** unless explicitly allowed. In unattended mode this causes a death spiral: Claude retries the same blocked command 7+ times, wasting tokens and time. Observed in `iteration_PH1-S2-BULK-DEVICE-CREATE_0.json` lines 155-171 where `vitest run` was denied repeatedly.

**Goal:** Two-layer fix:
1. **Pre-approve** known validation commands via `--allowedTools` flag
2. **Detect** approval failures in the stream-json and abort early (safety net)

## Approach

### Layer 1: Pre-Approve Commands (`src/barf`)

Build `--allowedTools` args from `.barfrc` validation commands. The Claude CLI supports:
```
--allowedTools "Bash(pnpm test:*)" "Bash(pnpm lint:*)" "Bash(pnpm typecheck:*)"
```

**Extract commands from existing `.barfrc` config:**
- `TEST_COMMAND` → `Bash({command}:*)`
- `LINT_COMMAND` → `Bash({command}:*)`
- `TYPE_CHECK_COMMAND` → `Bash({command}:*)`

These already exist in config but aren't passed to Claude. Add a function to build the `--allowedTools` array from them.

### Layer 2: Stream Detection (`src/lib/context.sh`)

In `context_monitor_stream()`, detect tool approval failures by parsing `tool_result` messages:

```
"is_error": true + content matches "requires approval" or "contains multiple operations"
```

When detected:
- Increment a counter
- If counter >= 3 (consecutive): set a flag file, log the blocked command
- Main loop reads flag → exits with new `EXIT_TOOL_APPROVAL=8`

### New Exit Code

Add `EXIT_TOOL_APPROVAL=8` to `src/lib/errors.sh`. Main loop in `src/barf` handles it by logging actionable advice: "Add the blocked command to .barfrc or approve manually."

## Files to Modify

### `src/lib/errors.sh`
- Add `EXIT_TOOL_APPROVAL=8`
- Add case in `on_exit()` reason mapping

### `src/lib/config.sh`
- Add `ALLOWED_BASH_PATTERNS` default (empty)
- Validate: same security checks as `validate_test_command`

### `src/lib/context.sh` — `context_monitor_stream()`
- After line 123 (tool name extraction), add tool_result parsing:
  - Parse `type == "user"` messages with `tool_result` content
  - Check for `"is_error": true` AND content containing "requires approval"
  - Write approval failure count to a flag file (same pattern as context/tool files)
  - Use existing `${monitor_dir}` for the flag file

### `src/barf` — `run_claude_iteration()` (~line 248)
- Build `--allowedTools` array from config commands:
  ```bash
  build_allowed_tools() {
      local -a tools=()
      [[ -n "${TEST_COMMAND:-}" ]] && tools+=("Bash(${TEST_COMMAND}:*)")
      [[ -n "${LINT_COMMAND:-}" ]] && tools+=("Bash(${LINT_COMMAND}:*)")
      [[ -n "${TYPE_CHECK_COMMAND:-}" ]] && tools+=("Bash(${TYPE_CHECK_COMMAND}:*)")
      # User-defined extra patterns
      if [[ -n "${ALLOWED_BASH_PATTERNS:-}" ]]; then
          IFS=',' read -ra patterns <<< "${ALLOWED_BASH_PATTERNS}"
          for p in "${patterns[@]}"; do
              tools+=("Bash(${p})")
          done
      fi
      printf '%s\n' "${tools[@]}"
  }
  ```
- Pass to claude: `--allowedTools "${allowed_tools[@]}"` (only if array non-empty)

### `src/barf` — build loop (~line 400-600)
- After `run_claude_iteration`, check for approval flag file
- If found with count >= 3: set `EXIT_REASON`, exit with `EXIT_TOOL_APPROVAL`

### `.barfrc.example`
- Document new `ALLOWED_BASH_PATTERNS` config key

## Existing Functions to Reuse

| Function | File | Purpose |
|----------|------|---------|
| `validate_test_command()` | `src/lib/core.sh:181` | Security validation for bash commands — reuse for ALLOWED_BASH_PATTERNS entries |
| `context_monitor_stream()` | `src/lib/context.sh` | Already parses stream-json line-by-line — add detection here |
| `die()` | `src/lib/errors.sh:98` | Error exit with reason |
| Monitor dir pattern | `src/lib/context.sh:60-70` | Existing tmpdir + flag file pattern for inter-process comms |

## Verification

1. **Unit tests** (`tests/unit/test_config.bats`):
   - `build_allowed_tools` returns correct format from config vars
   - Empty config → empty array (no `--allowedTools` flag)
   - `ALLOWED_BASH_PATTERNS` with commas → split correctly
   - Security: reject metacharacters in patterns

2. **Unit tests** (`tests/unit/test_context.bats`):
   - Stream line with `"requires approval"` + `is_error: true` → increments counter
   - 3 consecutive failures → flag file created
   - Normal tool_result (success) → counter resets

3. **Integration test**: Run barf with a .barfrc that has `TEST_COMMAND="pnpm test"` and verify `--allowedTools` appears in the claude command (mock claude binary)

4. **Manual**: Re-run the BULK-DEVICE-CREATE iteration with the fix and verify no approval spiral
