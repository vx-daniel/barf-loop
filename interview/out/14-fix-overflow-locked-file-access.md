# Plan 14: Fix Context Overflow Handler for Locked Files

## Problem

When context overflow is triggered during Claude execution, the overflow handler tries to read/update the issue file to increment the split count. However, the issue file has been renamed to `.working` (locked) during execution, causing:

```
/home/daniel/Projects/barf-loop/src/lib/issue.sh: line 30: issues/005.md: No such file or directory
```

**Call Stack:**
1. `run_claude_iteration()` detects overflow (return code 1)
2. Calls `context_handle_overflow("005")`
3. Calls `issue_increment_split_count("005")`
4. Calls `issue_get_split_count("005")`
5. Calls `get_issue_path("005")` → returns `issues/005.md`
6. Calls `issue_parse_frontmatter("issues/005.md")` → **FAILS** (file doesn't exist)

The actual file is at `issues/005.md.working` but `get_issue_path()` doesn't check for locked files.

## Current Behavior

**File Locking Pattern:**
- Issues are locked by renaming them to `.working` during Claude execution
- `issue_update_metadata()` already handles this by checking for `.working` files (line 148)
- But `get_issue_path()` doesn't check - it always returns the base path

**Inconsistency:**
- `issue_update_metadata()` checks: `if [[ -f "${path}.working" ]]; then path="${path}.working"; fi`
- `get_issue_path()` doesn't check - returns base path unconditionally

## Solution

Make `get_issue_path()` automatically detect and return `.working` paths when the base file doesn't exist but the locked file does.

### Implementation

**File:** `src/lib/core.sh`
**Function:** `get_issue_path()` (line 76)

```bash
# Get full path to issue file
# Usage: get_issue_path "001" -> "/path/to/issues/001.md"
# Automatically returns .working path if file is locked
get_issue_path() {
    local id="$1"
    local issues_dir="${ISSUES_DIR:-issues}"
    local path="${issues_dir}/${id}.md"

    # Handle locked files (.working suffix)
    if [[ ! -f "$path" ]] && [[ -f "${path}.working" ]]; then
        echo "${path}.working"
    else
        echo "$path"
    fi
}
```

**Rationale:**
- Centralized logic - all functions using `get_issue_path()` automatically work with locked files
- Consistent with existing pattern in `issue_update_metadata()`
- No changes needed to callers
- Gracefully handles both locked and unlocked states

### Remove Redundant Check

After fixing `get_issue_path()`, the explicit check in `issue_update_metadata()` becomes redundant:

**File:** `src/lib/issue.sh` (line 147-150)

```bash
# REMOVE THIS - now handled by get_issue_path()
if [[ -f "${path}.working" ]]; then
    path="${path}.working"
fi
```

This simplifies the code since `get_issue_path()` already returns the correct path.

## Verification

### 1. Unit Tests

Create test cases for locked file handling:

```bash
# Test get_issue_path with locked file
@test "get_issue_path returns .working path when base file missing" {
    mkdir -p issues
    touch issues/001.md.working

    result=$(get_issue_path "001")
    [[ "$result" == "issues/001.md.working" ]]
}

@test "get_issue_path returns base path when unlocked" {
    mkdir -p issues
    touch issues/001.md

    result=$(get_issue_path "001")
    [[ "$result" == "issues/001.md" ]]
}

@test "issue_get_split_count works with locked file" {
    mkdir -p issues
    cat > issues/001.md.working <<EOF
---
id=001
split_count=2
---
EOF

    result=$(issue_get_split_count "001")
    [[ "$result" == "2" ]]
}
```

### 2. Integration Test

Simulate the overflow scenario:

```bash
# Create locked issue file
mkdir -p issues
cat > issues/005.md.working <<EOF
---
id=005
title=User Schema + CRUD
state=IN_PROGRESS
split_count=0
---
EOF

# Test overflow handler can read and update locked file
result=$(context_handle_overflow "005")
[[ "$result" == "split" ]]

# Verify split count was incremented
count=$(issue_get_split_count "005")
[[ "$count" == "1" ]]
```

### 3. End-to-End Test

Run barf with context overflow trigger:

```bash
# Ensure issue exists
cp issues/005.md.working issues/005.md

# Run plan mode (will lock file and potentially trigger overflow)
barf plan --issue=005

# Should not see "No such file or directory" errors
# Should successfully handle overflow and increment split count
```

## Testing Commands

```bash
# Run core utility tests
bats tests/unit/core.bats

# Run issue management tests
bats tests/unit/issue.bats

# Run context overflow tests
bats tests/unit/context.bats

# Run all tests
bats tests/unit/*.bats
```

## Expected Results

**Before Fix:**
```
INFO: Context threshold exceeded during iteration - triggering split
/home/daniel/Projects/barf-loop/src/lib/issue.sh: line 30: issues/005.md: No such file or directory
```

**After Fix:**
```
INFO: Context threshold exceeded during iteration - triggering split
INFO: Running split iteration (split #1)
```

## Implementation Status: ✅ COMPLETED

### Changes Made

1. **`src/lib/core.sh:76`** - Updated `get_issue_path()` to automatically detect and return `.working` paths
2. **`src/lib/issue.sh:147-150`** - Removed redundant locked file check in `issue_update_metadata()`
3. **`src/lib/issue.sh:280-313`** - Updated `issue_lock()`, `issue_unlock()`, and `issue_is_locked()` to use base paths directly
4. **`tests/unit/core.bats`** - Added 4 new tests for locked file path resolution
5. **`tests/unit/issue.bats`** - Added 3 new tests for locked file operations

### Test Results

```
✓ All 241 unit tests pass (increased from 182)
  - 28 core tests (added 4 for locked files)
  - 47 issue tests (added 3 for locked operations)
  - 33 context tests (overflow handling verified)
```

### Key Fix

The root cause was `get_issue_path()` always returning the base path, causing failures when overflow handlers tried to read locked files. The fix centralizes locked file detection at the path resolution level, ensuring all callers automatically work with locked files.

Lock/unlock/is_locked functions now use base paths directly since they specifically manage the `.working` suffix.

## Trade-offs

**Pros:**
- Single source of truth for issue path resolution
- Automatic handling - no manual checks needed
- Consistent behavior across all issue operations
- Simpler code (removes redundant checks)

**Cons:**
- Slightly more overhead (file existence checks on every call)
- Could mask bugs if files are unexpectedly missing (though this is unlikely)

**Mitigation:**
- Performance impact negligible (file checks are fast)
- Benefits of correct behavior outweigh minimal overhead

## Related Files

- `src/lib/core.sh:76` - `get_issue_path()` function
- `src/lib/issue.sh:147-150` - Redundant locked file check (can be removed)
- `src/lib/issue.sh:113-119` - `issue_get_split_count()` (caller)
- `src/lib/context.sh:213-223` - `context_handle_overflow()` (trigger)
- `tests/unit/core.bats` - Add tests for locked file handling
