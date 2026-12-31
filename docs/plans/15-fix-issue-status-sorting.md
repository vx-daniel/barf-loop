# Fix Issue Status Sorting

## Problem Statement

When running `barf status`, issues were displayed out of order:
- Issue 210 appeared before 203 and 207
- Empty entries (`- **** []`) appeared in the output

Expected order: 001, 002, 003, 004, 005, 203, 207, 210
Actual order: 001, 002, 003, 004, 005, ****, 210, 203, 207

## Root Cause Analysis

### Phase 1: Investigation

**Location:** `src/lib/dashboard.sh:150-169`

The `generate_progress_md()` function lists issues using shell glob expansion:

```bash
for file in "$issues_dir"/*.md; do
    # Parse frontmatter
    # Output: echo "- **$id** [$state] $title"
done
```

**Issue #1: No Explicit Sorting**
- Relies on shell glob expansion order (`*.md`)
- Globs use lexicographic (string) sorting, not numeric
- While usually alphabetical, not guaranteed to be numerically ordered
- No explicit sorting by issue ID value

**Issue #2: Missing Validation**
- Line 168 outputs `echo "- **$id** [$state] $title"` even if variables are empty
- No check for malformed frontmatter before output
- Results in `- **** []` entries for files with parsing errors

**Issue #3: No Split Issue Handling**
- Split issues create children like `001-1`, `001-2`
- Need hierarchical sorting: parent before children
- Current glob order may not group children with parents

### Phase 2: Pattern Analysis

**Required Sorting Behavior:**

1. **Numeric sorting** - 203 < 207 < 210 (not string sort)
2. **Split hierarchy** - Group children with parents:
   - `001` (parent)
   - `001-1` (child)
   - `001-2` (child)
   - `002` (next parent)
3. **Validation** - Skip malformed issues

## Solution Implementation

**File:** `src/lib/dashboard.sh:145-172`

### Strategy

1. **Collect** issues into array with sort keys
2. **Generate sort keys** handling split issues:
   - Regular: `001` → `001.0`
   - Child: `001-1` → `001.1`
   - Child: `001-2` → `001.2`
3. **Sort** using version sort (`sort -V`)
4. **Validate** all fields before output

### Code Changes

```bash
# OLD: Direct iteration and output
for file in "$issues_dir"/*.md; do
    # Parse frontmatter
    echo "- **$id** [$state] $title" >> "$progress_file"
done

# NEW: Collect, sort, validate, output
declare -a issues=()

for file in "$issues_dir"/*.md; do
    # Parse frontmatter

    # Skip issues with missing fields
    [[ -z "$id" || -z "$title" || -z "$state" ]] && continue

    # Generate sort key
    local sort_key
    if [[ "$id" =~ ^([0-9]+)-([0-9]+)$ ]]; then
        # Split child: 001-1 -> 001.1
        sort_key="${BASH_REMATCH[1]}.${BASH_REMATCH[2]}"
    else
        # Regular: 001 -> 001.0
        sort_key="${id}.0"
    fi

    issues+=("${sort_key}|${id}|${state}|${title}")
done

# Sort and output
printf '%s\n' "${issues[@]}" | sort -t'|' -k1,1V | while IFS='|' read -r sort_key id state title; do
    echo "- **$id** [$state] $title" >> "$progress_file"
done
```

### Key Techniques

**Version Sort (`sort -V`):**
- Handles numeric sequences correctly: 1 < 2 < 10 < 100
- Works with dotted versions: 001.0 < 001.1 < 001.2

**Sort Key Transform:**
- Maps IDs to sortable keys preserving hierarchy
- `001` → `001.0` (parent sorts before children)
- `001-1` → `001.1` (first child)
- `001-2` → `001.2` (second child)

**Field Validation:**
- Check all fields non-empty before adding to array
- Prevents ghost entries from malformed frontmatter

## Testing Approach

The fix should be verified with:

1. **Numeric ordering** - Issues 001-210 in correct order
2. **Split hierarchy** - Parent followed by children in sequence
3. **Validation** - No empty entries for malformed files

Example test data:
- `001.md`, `002.md`, `003.md`, `004.md`, `005.md`
- `203.md`, `207.md`, `210.md` (test numeric, not alphabetic)
- `001-1.md`, `001-2.md` (test split hierarchy)
- Malformed file with missing frontmatter (should skip)

Expected output:
```
- **001** [PLANNED] First Issue
- **001-1** [NEW] Split Child 1
- **001-2** [NEW] Split Child 2
- **002** [PLANNED] Second Issue
- **003** [PLANNED] Third Issue
- **203** [NEW] Issue 203
- **207** [NEW] Issue 207
- **210** [NEW] Issue 210
```

## Related Code

**Split Issue Creation:** `src/prompts/PROMPT_split.md`
- Creates children with IDs like `${PARENT_ID}-1`, `${PARENT_ID}-2`
- Sets `parent=` and `children=` frontmatter fields

**Frontmatter Parser:** `src/lib/issue.sh:30-69`
- `issue_parse_frontmatter()` reads KEY=VALUE pairs
- Used throughout codebase for issue metadata

**Dashboard Generator:** `src/lib/dashboard.sh:102-172`
- `generate_progress_md()` creates PROGRESS.md
- Called by `barf status` command

## Technical Insights

**Bash Glob Ordering:**
- Globs typically return lexicographic order
- Not guaranteed by POSIX, implementation-dependent
- Explicit sorting required for predictable output

**Split Issue Design:**
- Hierarchical IDs enable natural sorting with transforms
- Alternative: Store sort order in frontmatter (more complex)
- Current approach: derive sort order from ID structure

**Defensive Parsing:**
- Always validate parsed data before use
- Shell scripts prone to empty variable bugs
- Early validation prevents cascading failures
