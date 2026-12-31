# Plan 13: Disable Auto-Compact for Claude Code

## Overview
Configure Claude Code to defer automatic conversation summarization (auto-compact) to maximum context capacity (100%), ensuring longest possible conversation retention before compaction occurs.

## Background
Claude Code automatically compacts conversation context at ~95% capacity. This can't be fully disabled, but can be deferred by setting `CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=100`, which delays compaction until context is completely full.

## Critical Files
- `src/barf` - Main CLI script (exports env var before Claude invocation)
- `AGENTS.md` - Operational guide (document the configuration)

## Implementation Steps

### 1. Export Environment Variable in Barf
**File:** `src/barf`
**Location:** `run_claude_iteration()` function, line ~177

Export `CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=100` before the Claude invocation:

```bash
# Disable auto-compact to maximize context retention
export CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=100

# Run Claude with PID capture for real-time interruption
# Use process substitution to background Claude and capture its PID
local monitor_exit=0
{
    substitute_prompt_vars "$prompt_file" | {
        claude -p \
            --permission-mode acceptEdits \
            --output-format stream-json \
            --model "$model" \
            --verbose 2>&1 &
        ...
```

**Rationale:**
- Exporting in the function ensures it's set for any project where barf runs
- Setting to 100% defers compaction to the absolute last moment
- More portable than project-specific `.claude/settings.local.json`

### 2. Document in AGENTS.md
**File:** `AGENTS.md`

Add new section under "## Patterns":

```markdown
### Claude Code Configuration

- **Auto-compact deferred:** Barf sets `CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=100` before launching Claude
  - Preserves full conversation context until absolutely necessary
  - Critical for long debugging sessions with context overflow handling
  - Exported in `src/barf:177` (run_claude_iteration function)
```

## Verification

1. **Verify the export is in place:**
   ```bash
   grep -A2 "Disable auto-compact" src/barf
   # Should show:
   # # Disable auto-compact to maximize context retention
   # export CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=100
   ```

2. **Test that barf runs without errors:**
   ```bash
   # Run unit tests to ensure no regressions
   bats tests/unit/*.bats
   ```

3. **Verify env var is set during execution:**
   Add temporary debug line after export in `src/barf`:
   ```bash
   export CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=100
   echo "DEBUG: CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=$CLAUDE_AUTOCOMPACT_PCT_OVERRIDE" >&2
   ```
   Then run a barf command and check stderr for confirmation

4. **Confirm in long sessions:**
   - During extended barf loop iterations, context should not compact prematurely
   - Monitor for compaction events (Claude will indicate when compacting)
   - Use `/context` in Claude session to verify threshold behavior

## Trade-offs
- **Pros:** Maximum context retention, better continuity for complex debugging
- **Cons:** Risk of hitting hard context limit (session crash/overflow), compaction happens at worst possible time
- **Mitigation:** Use `CLAUDE.md` for persistent instructions that survive compaction

## Notes
- This configuration is project-specific (`.claude/settings.local.json`)
- For global setting, add to `~/.config/claude/settings.json` instead
- Alternative: Use PreCompact hook to reinject critical context before compaction
