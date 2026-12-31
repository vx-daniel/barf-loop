# CLI Developer Review: Barf Implementation Plan

**Reviewer**: CLI Developer Specialist
**Date**: 2026-02-04
**Overall Assessment**: NOT PRODUCTION-READY - Critical UX gaps

---

## Executive Summary

The barf CLI design shows strong architectural thinking but has **critical CLI UX gaps** that will frustrate users and hinder adoption. The interface is underspecified, error handling is vague, and cross-platform considerations are missing.

---

## 1. CLI Interface Design

### Critical Issue: Inconsistent Argument Parsing

```bash
barf build                 # Auto-select
barf build 001             # Positional issue ID
barf build 001 --max 10    # Mixed positional and flags
```

What about `barf build --max 10`? Or `barf build 001 10`?

### Recommendation: GNU-style Flags

```bash
barf build [--issue=001] [--max=10] [--model=sonnet]
barf plan [--issue=001] [--max=5]
barf status [--format=json|markdown|text]
```

### Critical Issue: No Help/Version Commands

**Missing:**
```bash
barf --help
barf build --help
barf --version
```

**Add:**
```bash
show_help() {
    cat <<EOF
barf - Bash AI-driven Recursive Feedback loop

USAGE:
    barf <mode> [OPTIONS]

MODES:
    plan    Plan implementation for an issue
    build   Build/implement planned issue
    status  Show progress dashboard

OPTIONS:
    --issue=ID    Specific issue ID (default: auto-select)
    --max=N       Max iterations (default: unlimited)
    -h, --help    Show this help
    -v, --version Show version

EXAMPLES:
    barf build                    # Auto-select and build
    barf build --issue=001        # Build specific issue
    barf plan --max=5             # Plan with iteration limit
EOF
}
```

### Critical Issue: Mode Validation Defaults to Build on Typo

```bash
MODE=${1:-build}  # Typo "biuld" -> defaults to build silently!
```

**DANGEROUS.** Fix:

```bash
VALID_MODES="plan build status"
MODE=${1:-}

if [[ -z "$MODE" ]]; then
    die "No mode specified. Try 'barf --help'"
fi

if ! echo "$VALID_MODES" | grep -qw "$MODE"; then
    die "Invalid mode '$MODE'. Valid modes: $VALID_MODES"
fi
```

---

## 2. Argument Parsing

### Current: Brittle Positional Args

```bash
MODE=${1:-build}
ISSUE_ID=${2:-}
MAX_ITERATIONS=${3:-0}
```

### Recommended: getopt-style Loop

```bash
MODE=""
ISSUE_ID=""
MAX_ITERATIONS=0

# Parse mode (required)
if [[ $# -eq 0 ]] || [[ "$1" == "--help" ]]; then
    show_help; exit 0
fi
MODE="$1"; shift

# Parse flags
while [[ $# -gt 0 ]]; do
    case "$1" in
        --issue=*) ISSUE_ID="${1#*=}"; shift ;;
        --max=*) MAX_ITERATIONS="${1#*=}"; shift ;;
        -v|--verbose) VERBOSE=1; shift ;;
        -h|--help) show_help; exit 0 ;;
        *) die "Unknown option: $1" ;;
    esac
done
```

---

## 3. Output & Feedback

### Critical Issue: No Progress Indication

User sees:
```
Auto-selected issue: 001
[... 5 minutes of silence ...]
```

**Fix:**
```bash
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "🔨 ITERATION $ITERATION - Issue $ISSUE_ID"
echo "Mode: $MODE | Model: $(get_model_for_mode "$MODE")"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

echo -n "⏳ Running Claude... "
# ... execute ...
echo "✓ Done (${DURATION}s)"

echo -n "🧪 Running tests... "
# ... execute ...
echo "✓ Passed"
```

### Issue: No Summary After Completion

```bash
if issue_is_complete "$ISSUE_ID"; then
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "✅ Issue $ISSUE_ID completed in $ITERATION iterations"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
fi
```

---

## 4. Error Messages

### Current: Vague and Unhelpful

```bash
die "Issue 001 not found"
```

### Recommended: Actionable

```bash
die "Issue 001 not found

Searched for: issues/001.md
Directory contents:
$(ls -1 issues/*.md 2>/dev/null | head -5 || echo '  (none)')

To create a new issue:
  cp issues/TEMPLATE.md issues/001.md
"
```

---

## 5. Cross-Platform Compatibility

### Issue: Bash Version Not Checked

macOS ships bash 3.2. Users hit cryptic errors.

```bash
if ((BASH_VERSINFO[0] < 4)); then
    echo "Error: barf requires bash 4.0+" >&2
    echo "Current: $BASH_VERSION" >&2
    echo "Install: brew install bash (macOS)" >&2
    exit 1
fi
```

### Issue: Dependencies Not Checked

```bash
require_command() {
    if ! command -v "$1" &>/dev/null; then
        die "Required command not found: $1
Install:
  macOS:  brew install $1
  Ubuntu: sudo apt install $1"
    fi
}

require_command jq
require_command envsubst
```

---

## 6. Exit Codes

### Current: Undefined

### Recommended:

```bash
readonly EXIT_SUCCESS=0
readonly EXIT_GENERAL_ERROR=1
readonly EXIT_INVALID_USAGE=2
readonly EXIT_ISSUE_NOT_FOUND=3
readonly EXIT_TESTS_FAILED=4
readonly EXIT_CONTEXT_OVERFLOW=5
readonly EXIT_MISSING_DEPENDENCY=6
```

Document in help:
```
EXIT CODES:
    0   Success
    1   General error
    2   Invalid usage
    3   Issue not found
    4   Tests failed
    5   Context overflow
    6   Missing dependency
```

---

## 7. Additional UX Issues

### Missing: Dry-Run Mode
```bash
barf build --issue=001 --dry-run
```

### Missing: Verbose/Quiet Modes
```bash
barf build -v    # Verbose
barf build -q    # Quiet (CI-friendly)
```

### Missing: Shell Completion
```bash
# completions/barf-completion.bash
_barf_completions() {
    local cur="${COMP_WORDS[COMP_CWORD]}"
    local prev="${COMP_WORDS[COMP_CWORD-1]}"

    case "$prev" in
        barf) COMPREPLY=($(compgen -W "plan build status --help" -- "$cur")) ;;
        plan|build) COMPREPLY=($(compgen -W "--issue --max --model" -- "$cur")) ;;
    esac
}
complete -F _barf_completions barf
```

---

## Summary of Critical Gaps

| Category | Severity | Issue |
|----------|----------|-------|
| Argument parsing | HIGH | No flag support, positional args brittle |
| Help text | HIGH | No --help, --version |
| Mode validation | HIGH | Defaults to build on typo (dangerous) |
| Issue ID validation | MEDIUM | No format/injection checks |
| Progress feedback | MEDIUM | No user feedback during iterations |
| Error messages | MEDIUM | Vague, no actionable guidance |
| Exit codes | MEDIUM | Undefined, breaks CI |
| Platform checks | LOW | No bash version check |

---

## Recommended Implementation Order

**Before any functional code:**

1. **CLI scaffolding** (lib/cli.sh):
   - Argument parsing with flags
   - Help text
   - Mode validation
   - Exit codes

2. **Validation layer** (lib/validate.sh):
   - Bash version check
   - Dependency checks
   - Issue ID format validation

3. **User feedback** (lib/output.sh):
   - Progress indicators
   - Colored output helpers
   - Error message builders

4. **Write BATS tests** for all above

**Then implement core features.**

---

## Final Verdict

**A powerful tool with poor UX won't be adopted. A simple tool with excellent UX will be loved.**

Dedicate **Phase 0** (before 1.1) to "CLI Foundation":
- Argument parsing
- Validation
- Help text
- Error handling
- Progress feedback

Get the UX right before building features.
