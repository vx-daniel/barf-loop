# 28 - Fix Shellcheck Errors Across Codebase

## Context

Running `./test.sh` (which runs `shellcheck` on all `.sh` files and `src/barf`) produces **814 warnings** across 14 files. The `.shellcheckrc` enables `require-variable-braces` which generates the bulk (801) of SC2250 style warnings. There are also 13 real warnings that need manual fixes.

## Error Breakdown

| Code | Count | Severity | Description |
|------|-------|----------|-------------|
| SC2250 | 801 | style | `$var` → `${var}` (from `require-variable-braces`) |
| SC2115 | 4 | warning | `rm -rf "$var/$id"` should use `${var:?}` to prevent expanding to `/` |
| SC2064 | 4 | warning | Trap with double quotes expands vars at definition, not signal time |
| SC2076 | 2 | warning | Quotes on RHS of `=~` cause literal match instead of regex |
| SC2248 | 1 | style | Unquoted variable in `return $exit_code` |
| SC2129 | 1 | style | Use grouped redirects `{ cmd1; cmd2; } >> file` |
| SC2012 | 1 | info | Use `find` instead of `ls` for non-alphanumeric filenames |

## Plan

### Step 1: Auto-fix SC2250 (bulk brace insertion)

Use `shellcheck --format=diff <file> | patch -p1` for each file to auto-apply all SC2250 fixes. This also picks up SC2248.

**Files:** `src/barf`, all `src/lib/*.sh`, `src/plugins/*.sh`

### Step 2: Fix SC2115 — rm -rf safety (4 occurrences)

**File:** `src/lib/issue.sh` lines 740, 785, 841

Change `rm -rf "$lock_dir/$id"` → `rm -rf "${lock_dir:?}/${id:?}"`

### Step 3: Fix SC2064 — trap expansion (4 occurrences)

**Files:**
- `src/barf` line 233: `trap "rm -f '$claude_pid_file'" RETURN`
- `src/lib/context.sh` line 87: `trap "rm -f '$context_file' '$tool_file'" EXIT`

These use double quotes so variables expand at definition time, which is actually the **intended behavior** here (local variable captured at function entry). However shellcheck can't verify this. Fix by restructuring to avoid the warning while preserving the intent.

### Step 4: Fix SC2076 — regex quoting (2 occurrences)

**File:** `src/lib/issue.sh` line 509

Change `[[ " $valid " =~ " $to " ]]` → `[[ " ${valid} " =~ " ${to} " ]]` (quotes removed from RHS of `=~`)

Note: The SC2250 auto-fix will brace the vars but won't fix the `=~` quoting. Need manual fix.

### Step 5: Fix SC2129 — grouped redirects (1 occurrence)

**File:** `src/lib/issue.sh` line 971

Group consecutive `>> "$path"` redirects into `{ ...; } >> "$path"`.

### Step 6: Fix SC2012 — ls to find (1 occurrence)

**File:** `src/lib/errors.sh` line 123

Change `ls -1 "$issues_dir"/*.md` to `find "$issues_dir" -maxdepth 1 -name "*.md"`.

### Step 7: Verify

Run `./test.sh` and confirm zero shellcheck warnings.

## Verification

```bash
# Run shellcheck on all files
./test.sh

# Run existing bats tests to ensure no regressions
bats tests/unit/*.bats tests/integration/*.bats
```
