# Fix: core.bats ERR trap interference + doctor.sh arithmetic safety

## Context

The new ERR/signal/EXIT traps added to `errors.sh` for exit reason capture interfere with bats when sourced via `load_lib "errors"` in test setup(). This is the same pattern already fixed in `exit_reason.bats` — traps installed in bats' own process cause tests to silently crash.

Currently: `tests/unit/core.bats` test 2 ("check_bash_version fails when MIN_BASH_MAJOR_VERSION exceeds current") silently crashes, showing "Executed 29 instead of expected 30 tests".

Additionally, `doctor.sh` uses `((counter++))` which returns exit 1 when counter=0 (bash `((0))` is falsy). While doctor tests pass now because `doctor.sh` doesn't source `errors.sh`, this is a latent bug that will break if the source chain ever changes.

## Changes

### 1. Fix `tests/unit/core.bats` — remove `load_lib "errors"` from setup()
**File:** `tests/unit/core.bats`

Same fix as exit_reason.bats: remove `load_lib "errors"` and `load_lib "log"` from setup(). Tests that need errors.sh should source it inside `run bash -c "..."` subshells.

- Remove lines 8-9 (`load_lib "errors"`, `load_lib "log"`) from setup()
- Test 1 (`check_bash_version succeeds on bash 4+`): Change to `run bash -c` subshell that sources errors, log, constants, core
- Test 2 (`check_bash_version fails...`): Already uses `run bash -c` — works fine once setup traps are removed
- Tests 3-6 (`require_command`): Change to `run bash -c` subshells
- Test 7 (`check_dependencies`): Already uses `run bash -c` — no change needed
- Tests 8-16 (`substitute_prompt_vars`): Need core.sh functions directly — keep `load_lib "constants"` and `load_lib "core"` in setup, but skip errors/log since substitute_prompt_vars doesn't need them
- Tests 17-30 (`validate_issue_id`, `get_issue_path`): Same — only need core.sh functions

### 2. Harden `src/lib/doctor.sh` — safe arithmetic increments
**File:** `src/lib/doctor.sh`

Change all `((errors++))` and `((warnings++))` to `errors=$((errors + 1))` and `warnings=$((warnings + 1))`. Assignment form always returns exit 0.

Lines to change: 38, 54, 73, 77, 93, 109, 127

## Verification

```bash
# Run core.bats — all 30 tests should pass with NO "Executed N instead of expected" warning
bats tests/unit/core.bats

# Run doctor.bats — all 15 should pass
bats tests/unit/doctor.bats

# Run full suite — should show "Executed 402" with no warnings
bats tests/unit/*.bats
```
