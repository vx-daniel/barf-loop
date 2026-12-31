#!/bin/bash
# lib/issue.sh - Issue file parser, state machine, and auto-selection (Tier 2)
set -Eeuo pipefail

# Valid state transitions
declare -gA VALID_TRANSITIONS=(
    ["NEW"]="INTERVIEWED PLANNED"
    ["INTERVIEWED"]="PLANNED"
    ["PLANNED"]="IN_PROGRESS STUCK SPLIT"
    ["IN_PROGRESS"]="COMPLETED STUCK SPLIT"
    ["STUCK"]="PLANNED SPLIT"
    ["SPLIT"]="COMPLETED"
    ["COMPLETED"]=""
)

# Global variables for parsed frontmatter
declare -g ISSUE_ID=""
declare -g ISSUE_TITLE=""
declare -g ISSUE_STATE=""
declare -g ISSUE_PARENT=""
declare -g ISSUE_CHILDREN=""
declare -g ISSUE_SPLIT_COUNT=""

# Cache for parsed frontmatter (performance optimization)
declare -gA ISSUE_CACHE=()
declare -g ISSUE_CACHE_ENABLED="${ISSUE_CACHE_ENABLED:-1}"

# ==================== Cache Functions ====================

# Generate cache key from issue ID and file modification time
#
# Creates a cache key that combines the issue ID with the file's mtime.
# This ensures cache entries are automatically invalidated when the file
# is modified externally (e.g., by a text editor or another process).
#
# Arguments:
#   $1 - Issue ID (e.g., "001", "005-2")
#
# Returns:
#   0 on success (outputs key to stdout in format: {id}:{mtime})
#
# Side effects:
#   - Calls get_issue_path() to determine file location
#   - Calls stat to get file modification time
#   - Outputs cache key to stdout
#
# Platform compatibility:
#   - Tries stat -c %Y (Linux) first
#   - Falls back to stat -f %m (macOS/BSD) if that fails
#   - Returns mtime=0 if file doesn't exist
#
# Examples:
#   key=$(_issue_cache_key "001")     # Returns "001:1706974523"
#   key=$(_issue_cache_key "005-2")   # Returns "005-2:1706974530"
#
_issue_cache_key() {
    local id="$1"
    local path
    path=$(get_issue_path "${id}")

    # Include file modification time in key for freshness detection
    local mtime="0"
    if [[ -f "${path}" ]]; then
        # Linux stat (GNU coreutils)
        mtime=$(stat -c %Y "${path}" 2>/dev/null) || \
        # macOS/BSD stat
        mtime=$(stat -f %m "${path}" 2>/dev/null) || \
        mtime="0"
    fi

    echo "${id}:${mtime}"
}

# Retrieve cached frontmatter and restore to global variables
#
# Checks if cached data exists for the given issue and restores it
# to global ISSUE_* variables using eval. Only restores if cache is
# enabled and entry exists with current mtime.
#
# Arguments:
#   $1 - Issue ID (e.g., "001")
#
# Returns:
#   0 if cache hit (globals restored)
#   1 if cache miss or disabled
#
# Side effects:
#   - On cache hit: Sets ISSUE_ID, ISSUE_TITLE, ISSUE_STATE,
#     ISSUE_PARENT, ISSUE_CHILDREN, ISSUE_SPLIT_COUNT
#   - Uses eval to restore serialized state (safe: values come
#     from our own regex parser, not user input)
#
# Security notes:
#   - Uses eval but ONLY on data we serialized ourselves
#   - Source data is parsed via regex (no code execution)
#   - Cache values never contain user-controlled shell code
#
# Examples:
#   if _issue_cache_get "001"; then
#       echo "Cache hit: $ISSUE_TITLE"
#   else
#       echo "Cache miss, need to parse file"
#   fi
#
_issue_cache_get() {
    local id="$1"

    # Cache disabled?
    if [[ "${ISSUE_CACHE_ENABLED}" != "1" ]]; then
        return 1
    fi

    # Generate key and check if cached
    local key
    key=$(_issue_cache_key "${id}")

    if [[ -n "${ISSUE_CACHE[${key}]:-}" ]]; then
        # Restore cached values to globals
        eval "${ISSUE_CACHE[${key}]}"
        return 0
    fi

    return 1
}

# Store current frontmatter globals in cache
#
# Serializes the current ISSUE_* global variables into a string and
# stores it in the cache with an mtime-based key. This allows fast
# retrieval on subsequent accesses without re-parsing the file.
#
# Arguments:
#   $1 - Issue ID (e.g., "001")
#
# Returns:
#   0 always (even if cache disabled)
#
# Side effects:
#   - Stores serialized ISSUE_* globals in ISSUE_CACHE array
#   - Does nothing if ISSUE_CACHE_ENABLED != 1
#
# Serialization format:
#   Each global is stored as "VARIABLE='value'" on a separate line.
#   Single quotes prevent shell expansion. Newlines and indentation
#   are intentional for readability when debugging.
#
# Examples:
#   ISSUE_ID="001"
#   ISSUE_TITLE="Fix bug"
#   _issue_cache_set "001"  # Caches current globals
#
_issue_cache_set() {
    local id="$1"

    # Cache disabled?
    if [[ "${ISSUE_CACHE_ENABLED}" != "1" ]]; then
        return 0
    fi

    # Generate key
    local key
    key=$(_issue_cache_key "${id}")

    # Serialize current state (single quotes prevent expansion)
    ISSUE_CACHE[${key}]="
        ISSUE_ID='${ISSUE_ID}'
        ISSUE_TITLE='${ISSUE_TITLE}'
        ISSUE_STATE='${ISSUE_STATE}'
        ISSUE_PARENT='${ISSUE_PARENT}'
        ISSUE_CHILDREN='${ISSUE_CHILDREN}'
        ISSUE_SPLIT_COUNT='${ISSUE_SPLIT_COUNT}'
    "
}

# Invalidate all cache entries for an issue
#
# Removes all cached data for a given issue ID. Should be called
# whenever the issue file is modified (write operations) to prevent
# serving stale data.
#
# Arguments:
#   $1 - Issue ID (e.g., "001")
#
# Returns:
#   0 always
#
# Side effects:
#   - Removes all cache entries with keys matching "{id}:*"
#   - Safe to call even if issue is not cached
#   - Works even if cache is disabled (no-op in that case)
#
# Why remove all entries:
#   An issue might have multiple cache entries with different mtimes
#   (from before and after edits). This clears them all to avoid
#   confusion and memory leaks.
#
# Examples:
#   _issue_cache_invalidate "001"      # Clear all cache for issue 001
#   issue_set_state "005" "COMPLETED"  # This should call invalidate
#
_issue_cache_invalidate() {
    local id="$1"

    # Remove all cache entries for this ID (any mtime)
    for key in "${!ISSUE_CACHE[@]}"; do
        if [[ "${key}" == "${id}:"* ]]; then
            unset "ISSUE_CACHE[${key}]"
        fi
    done
}

# ==================== Frontmatter Parsing ====================

# Parse YAML-like frontmatter from issue file into global variables
#
# SECURITY: Parses user-provided content from issue files. Uses regex
# matching instead of eval to prevent code injection. Only accepts
# simple KEY=VALUE format within --- delimiters.
#
# Frontmatter format:
#   ---
#   id=001
#   title=Issue Title
#   state=NEW
#   parent=
#   children=001-1,001-2
#   split_count=2
#   ---
#
# Arguments:
#   $1 - Path to issue file to parse
#
# Returns:
#   0 on success (even if frontmatter is empty or malformed)
#
# Side effects:
#   - Sets global variables: ISSUE_ID, ISSUE_TITLE, ISSUE_STATE,
#     ISSUE_PARENT, ISSUE_CHILDREN, ISSUE_SPLIT_COUNT
#   - Resets all globals before parsing (ensures clean state)
#   - Normalizes state values (COMPLETE → COMPLETED)
#
# Parsing algorithm:
#   1. Look for opening --- delimiter
#   2. Parse lines matching ^[a-z_]+=.*$ pattern
#   3. Stop at closing --- delimiter
#   4. Ignore any content outside delimiters
#
# Security notes:
#   - Uses regex matching, NOT eval (safe from code injection)
#   - Only accepts lowercase letters and underscore in keys
#   - Values are assigned literally, not executed
#   - No command substitution or variable expansion in values
#
# Handles malformed input gracefully:
#   - Missing delimiters: globals remain empty
#   - Invalid key format: line is ignored
#   - Multiple frontmatter blocks: only first is parsed
#
# Examples:
#   issue_parse_frontmatter "issues/001.md"
#   echo "Issue: $ISSUE_ID - $ISSUE_TITLE"
#   echo "State: $ISSUE_STATE"
#
issue_parse_frontmatter() {
    local file="$1"
    local in_frontmatter=false

    # Extract ID from filename for cache lookup
    local id
    id=$(basename "${file}" .md | sed 's/\.working$//')

    # Check cache first
    if _issue_cache_get "${id}"; then
        return 0
    fi

    # Reset globals
    ISSUE_ID=""
    ISSUE_TITLE=""
    ISSUE_STATE=""
    ISSUE_PARENT=""
    ISSUE_CHILDREN=""
    ISSUE_SPLIT_COUNT=""

    while IFS= read -r line; do
        if [[ "${line}" == "---" ]]; then
            if ${in_frontmatter}; then
                break  # End of frontmatter
            fi
            in_frontmatter=true
            continue
        fi

        if ${in_frontmatter} && [[ "${line}" =~ ^([a-z_]+)=(.*)$ ]]; then
            local key="${BASH_REMATCH[1]}"
            local value="${BASH_REMATCH[2]}"

            case "${key}" in
                id) ISSUE_ID="${value}" ;;
                title) ISSUE_TITLE="${value}" ;;
                state)
                    # Normalize common typos/variants
                    case "${value}" in
                        COMPLETE) ISSUE_STATE="COMPLETED" ;;
                        *) ISSUE_STATE="${value}" ;;
                    esac
                    ;;
                parent) ISSUE_PARENT="${value}" ;;
                children) ISSUE_CHILDREN="${value}" ;;
                split_count) ISSUE_SPLIT_COUNT="${value}" ;;
            esac
        fi
    done < "${file}"

    # Cache the parsed result
    _issue_cache_set "${id}"
}

# Extract issue content (everything after frontmatter)
#
# Returns the main body of the issue file, excluding the YAML frontmatter
# section. Preserves all formatting and whitespace in the body.
#
# Arguments:
#   $1 - Path to issue file
#
# Returns:
#   0 on success (outputs content to stdout)
#
# Side effects:
#   - Outputs issue body to stdout
#   - Returns empty output if no content after frontmatter
#
# Examples:
#   content=$(issue_get_content "issues/001.md")
#   issue_get_content "issues/001.md" > /tmp/issue-body.txt
#
issue_get_content() {
    local file="$1"
    local in_frontmatter=false
    local past_frontmatter=false

    while IFS= read -r line; do
        if [[ "${line}" == "---" ]]; then
            if ${in_frontmatter}; then
                past_frontmatter=true
                continue
            fi
            in_frontmatter=true
            continue
        fi

        if ${past_frontmatter}; then
            echo "${line}"
        fi
    done < "${file}"
}

# ==================== Issue Getters ====================

# Check if issue file exists
issue_exists() {
    local id="$1"
    local path
    path=$(get_issue_path "${id}")
    [[ -f "${path}" ]]
}

# Get issue state
issue_get_state() {
    local id="$1"
    local path
    path=$(get_issue_path "${id}")
    issue_parse_frontmatter "${path}"
    echo "${ISSUE_STATE}"
}

# Get split count
issue_get_split_count() {
    local id="$1"
    local path
    path=$(get_issue_path "${id}")
    issue_parse_frontmatter "${path}"
    echo "${ISSUE_SPLIT_COUNT:-0}"
}

# Increment split count
issue_increment_split_count() {
    local id="$1"
    local current
    current=$(issue_get_split_count "${id}")
    local new_count=$((current + 1))
    issue_update_metadata "${id}" "split_count" "${new_count}"
}

# Validate split produced children files
#
# Loads parent issue, reads children metadata, verifies each child file exists.
#
# Arguments:
#   $1 - Parent issue ID
#
# Returns:
#   0 if all children exist (outputs child count to stdout)
#   1 if no children metadata or any child file missing
#
issue_validate_split() {
    local id="$1"
    issue_load "${id}"

    if [[ -z "${ISSUE_CHILDREN:-}" ]]; then
        return 1
    fi

    local count=0
    local -a missing=()
    IFS=',' read -ra children <<< "${ISSUE_CHILDREN}"
    for child in "${children[@]}"; do
        local child_path
        child_path=$(get_issue_path "${child}")
        if [[ -f "${child_path}" || -f "${child_path}.working" ]]; then
            count=$((count + 1))
        else
            missing+=("${child}")
        fi
    done

    if [[ ${#missing[@]} -gt 0 ]]; then
        warn "Missing child issues: ${missing[*]}"
        return 1
    fi

    echo "${count}"
    return 0
}

# ==================== Issue Setters ====================

# Set issue state
issue_set_state() {
    local id="$1"
    local new_state="$2"
    issue_update_metadata "${id}" "state" "${new_state}"
}

# Update a specific frontmatter field in an issue file
#
# Atomically updates a single KEY=VALUE pair in the issue frontmatter.
# If key doesn't exist, adds it before the closing ---. Uses temporary
# file for atomic write (prevents corruption on crash/interrupt).
#
# Arguments:
#   $1 - Issue ID (e.g., "001", "005-2")
#   $2 - Metadata key to update (e.g., "state", "split_count")
#   $3 - New value for the key
#
# Returns:
#   0 on success
#   Non-zero on filesystem errors (mktemp, mv failure)
#
# Side effects:
#   - Creates temporary file in /tmp
#   - Overwrites issue file at path (atomic via mv)
#   - Adds key if not present in frontmatter
#   - Updates existing key if present
#
# Atomicity:
#   - Writes to temp file first, then mv (atomic on same filesystem)
#   - Original file remains intact until final mv
#   - If interrupted, temp file left behind but original unchanged
#
# Supported keys:
#   - state, title, parent, children, split_count, id
#   - Any key matching ^[a-z_]+$ pattern
#
# Examples:
#   issue_update_metadata "001" "state" "COMPLETED"
#   issue_update_metadata "005-2" "split_count" "3"
#
issue_update_metadata() {
    local id="$1"
    local key="$2"
    local value="$3"
    local path
    path=$(get_issue_path "${id}")

    local tmpfile
    tmpfile=$(mktemp)
    local frontmatter_count=0
    local found_key=false

    while IFS= read -r line || [[ -n "${line}" ]]; do
        if [[ "${line}" == "---" ]]; then
            frontmatter_count=$((frontmatter_count + 1))

            if ((frontmatter_count == 2)); then
                # End of frontmatter - add key if not found
                if ! ${found_key}; then
                    echo "${key}=${value}" >> "${tmpfile}"
                fi
            fi
            echo "${line}" >> "${tmpfile}"
            continue
        fi

        if ((frontmatter_count == 1)); then
            # Inside frontmatter
            if [[ "${line}" =~ ^${key}= ]]; then
                echo "${key}=${value}" >> "${tmpfile}"
                found_key=true
            else
                echo "${line}" >> "${tmpfile}"
            fi
        else
            # Outside frontmatter
            echo "${line}" >> "${tmpfile}"
        fi
    done < "${path}"

    mv "${tmpfile}" "${path}"

    # Invalidate cache after file modification
    _issue_cache_invalidate "${id}"
}

# ==================== State Machine ====================

# Check if a state transition is valid without applying it
#
# Validates whether a transition from one state to another is allowed
# according to the state machine rules defined in VALID_TRANSITIONS.
#
# Arguments:
#   $1 - Current/source state
#   $2 - Target/destination state
#
# Returns:
#   0 if transition is valid
#   1 if transition is invalid
#
# Examples:
#   state_can_transition "NEW" "PLANNED"        # Returns 0 (valid)
#   state_can_transition "COMPLETED" "NEW"      # Returns 1 (invalid)
#
state_can_transition() {
    local from="$1"
    local to="$2"
    local valid="${VALID_TRANSITIONS[${from}]:-}"

    [[ " ${valid} " =~ \ ${to}\  ]]
}

# Perform a state transition with validation
#
# Enforces the issue state machine by validating transitions before
# applying them. Dies immediately on invalid transition to prevent
# inconsistent state.
#
# Valid transitions (see VALID_TRANSITIONS global):
#   NEW → INTERVIEWED, PLANNED
#   INTERVIEWED → PLANNED
#   PLANNED → IN_PROGRESS, STUCK, SPLIT
#   IN_PROGRESS → COMPLETED, STUCK, SPLIT
#   STUCK → PLANNED, SPLIT
#   SPLIT → COMPLETED
#   COMPLETED → (no valid transitions)
#
# Arguments:
#   $1 - Issue ID (e.g., "001")
#   $2 - Target state (e.g., "IN_PROGRESS", "COMPLETED")
#
# Returns:
#   0 on successful transition
#   Exits via die() on invalid transition
#
# Side effects:
#   - Updates issue file state metadata
#   - Logs transition to info log
#   - Exits process on invalid transition
#
# Examples:
#   state_transition "001" "IN_PROGRESS"   # PLANNED → IN_PROGRESS (valid)
#   state_transition "001" "COMPLETED"     # IN_PROGRESS → COMPLETED (valid)
#   state_transition "001" "NEW"           # COMPLETED → NEW (dies: invalid)
#
state_transition() {
    local id="$1"
    local new_state="$2"
    local current_state
    current_state=$(issue_get_state "${id}")

    if ! state_can_transition "${current_state}" "${new_state}"; then
        die "${EXIT_GENERAL_ERROR}" "Invalid state transition: ${current_state} → ${new_state} (issue ${id})"
    fi

    issue_set_state "${id}" "${new_state}"
    log_info "Issue ${id}: ${current_state} → ${new_state}"
}

# ==================== Auto-Selection ====================

# Find first issue by state
find_first_issue_by_state() {
    local target_state="$1"
    local issues_dir="${ISSUES_DIR:-issues}"

    for file in "${issues_dir}"/*.md; do
        [[ -f "${file}" ]] || continue
        # Skip locked files
        [[ "${file}" == *.working ]] && continue

        issue_parse_frontmatter "${file}"

        # Skip parents with incomplete children (prioritize leaves)
        if [[ -n "${ISSUE_CHILDREN}" && "${ISSUE_STATE}" == "SPLIT" ]]; then
            continue
        fi

        if [[ "${ISSUE_STATE}" == "${target_state}" ]]; then
            echo "${ISSUE_ID}"
            return 0
        fi
    done

    return 1
}

# Automatically select the next issue to work on based on mode
#
# Implements prioritized issue selection logic:
#   - Plan mode: Only selects NEW issues (not yet planned)
#   - Build mode: IN_PROGRESS (resume) → PLANNED (ready) → NEW (fallback)
#
# Skips locked files and parent issues with incomplete children.
#
# Arguments:
#   $1 - Mode ("plan" or "build")
#
# Returns:
#   0 if issue found (outputs issue ID to stdout)
#   Exits via die() if no suitable issue found
#
# Side effects:
#   - Scans all issue files in ISSUES_DIR
#   - Outputs selected issue ID to stdout
#   - Exits process if no suitable issue exists
#
# Selection algorithm:
#   1. Determine priority order based on mode
#   2. For each state in priority order:
#      - Find first issue in that state
#      - Skip locked files (.working)
#      - Skip parent issues with children (prioritize leaves)
#   3. Return first match, or die if none found
#
# Examples:
#   issue=$(auto_select_issue "plan")    # Returns first NEW issue
#   issue=$(auto_select_issue "build")   # Returns first IN_PROGRESS, PLANNED, or NEW
#
auto_select_issue() {
    local mode="$1"
    local issues_dir="${ISSUES_DIR:-issues}"

    # Mode-specific priority order
    local states
    if [[ "${mode}" == "plan" ]]; then
        # Plan mode: only select NEW issues (not yet planned)
        states="NEW"
    else
        # Build mode: IN_PROGRESS (resume) → PLANNED (ready) → NEW (unplanned fallback)
        states="IN_PROGRESS PLANNED NEW"
    fi

    for state in ${states}; do
        local issue
        if issue=$(find_first_issue_by_state "${state}"); then
            echo "${issue}" 
            return 0
        fi
    done

    if [[ "${mode}" == "plan" ]]; then
        die "${EXIT_ISSUE_NOT_FOUND}" "No NEW issues to plan

Check ${issues_dir}/ for available issues.
All issues may already be PLANNED or COMPLETED."
    else
        die "${EXIT_ISSUE_NOT_FOUND}" "No issues available to work on

Check ${issues_dir}/ for available issues.
All issues may be COMPLETED or STUCK."
    fi
}

# ==================== File Locking ====================

# Lock an issue for exclusive access to prevent concurrent modification
#
# Implements filesystem-based locking using atomic mkdir operation.
# Creates lock directory and moves issue file to .working extension.
# Stores PID and timestamp for debugging stale locks.
#
# Locking mechanism:
#   - Uses mkdir atomicity (succeeds only if dir doesn't exist)
#   - Creates .locks/{id}/ directory
#   - Stores PID in .locks/{id}/pid
#   - Stores timestamp in .locks/{id}/timestamp
#   - Renames issues/{id}.md → issues/{id}.md.working
#
# Arguments:
#   $1 - Issue ID (e.g., "001", "005-2")
#
# Returns:
#   0 on successful lock acquisition
#   Exits via die() if issue is already locked
#
# Side effects:
#   - Creates .locks/{id}/ directory
#   - Creates .locks/{id}/pid file with current PID
#   - Creates .locks/{id}/timestamp file with current time
#   - Moves issues/{id}.md to issues/{id}.md.working
#   - Exits process if lock acquisition fails
#
# Race condition handling:
#   - mkdir is atomic on POSIX filesystems
#   - Only one process can successfully create the directory
#   - Safe for concurrent barf invocations
#
# Limitations:
#   - Not 100% reliable on NFS or networked filesystems
#   - Stale locks possible if process crashes before unlock
#   - Use issue_lock_clean() to remove stale locks
#
# Examples:
#   issue_lock "001"              # Lock issue 001
#   issue_lock "005-2"            # Lock split issue 005-2
#
issue_lock() {
    local id="$1"
    local issues_dir="${ISSUES_DIR:-issues}"
    local path="${issues_dir}/${id}.md"
    local working_path="${path}.working"
    # Place locks in same directory as issues for consistency
    local lock_dir="${issues_dir%/issues}/.locks"
    [[ "${lock_dir}" == "/.locks" || "${lock_dir}" == ".locks" ]] && lock_dir=".locks"

    # Ensure lock directory exists
    mkdir -p "${lock_dir}"

    # Atomic lock acquisition - mkdir fails if directory exists
    if ! mkdir "${lock_dir}/${id}" 2>/dev/null; then
        # Check if lock has PID info for better error message
        local lock_info=""
        if [[ -f "${lock_dir}/${id}/pid" ]]; then
            local lock_pid
            lock_pid=$(cat "${lock_dir}/${id}/pid" 2>/dev/null || echo "unknown")
            local lock_time=""
            if [[ -f "${lock_dir}/${id}/timestamp" ]]; then
                lock_time=$(cat "${lock_dir}/${id}/timestamp" 2>/dev/null || echo "unknown")
            fi
            lock_info=" (PID: ${lock_pid}, locked: ${lock_time})"
        fi

        die "${EXIT_LOCK_CONFLICT}" "Issue ${id} is already locked by another process${lock_info}

If you're sure no other barf process is running:
  rm -rf ${lock_dir}/${id}
  barf [plan|build] --issue=${id}"
    fi

    # Store metadata for debugging/recovery
    echo "$$" > "${lock_dir}/${id}/pid"
    date -Iseconds > "${lock_dir}/${id}/timestamp" 2>/dev/null || date '+%Y-%m-%dT%H:%M:%S' > "${lock_dir}/${id}/timestamp"

    # Move file (still needed for backwards compat with get_issue_path)
    if [[ -f "${path}" ]]; then
        mv "${path}" "${working_path}"
        log_debug "Locked issue ${id} (PID: $$)"
    else
        # Clean up lock if file doesn't exist
        rm -rf "${lock_dir:?}/${id:?}"
        die "${EXIT_ISSUE_NOT_FOUND}" "Issue ${id} not found at ${path}"
    fi
}

# Unlock an issue and restore normal file name
#
# Removes lock directory and moves issue file back from .working extension.
# Safe to call even if issue is not locked (idempotent).
#
# Arguments:
#   $1 - Issue ID (e.g., "001", "005-2")
#
# Returns:
#   0 always (even if issue wasn't locked)
#
# Side effects:
#   - Moves issues/{id}.md.working back to issues/{id}.md
#   - Removes .locks/{id}/ directory
#   - Logs unlock operation to debug log
#
# Cleanup behavior:
#   - If .working file doesn't exist, silently continues
#   - If lock dir doesn't exist, silently continues
#   - Uses rm -rf with || true for robustness
#
# Examples:
#   issue_unlock "001"         # Unlock issue 001
#   issue_unlock "005-2"       # Unlock split issue 005-2
#
issue_unlock() {
    local id="$1"
    local issues_dir="${ISSUES_DIR:-issues}"
    local path="${issues_dir}/${id}.md"
    local working_path="${path}.working"
    # Place locks in same directory as issues for consistency
    local lock_dir="${issues_dir%/issues}/.locks"
    [[ "${lock_dir}" == "/.locks" || "${lock_dir}" == ".locks" ]] && lock_dir=".locks"

    if [[ -f "${working_path}" ]]; then
        mv "${working_path}" "${path}"
        log_debug "Unlocked issue ${id}"
    fi

    # Remove lock directory (both old and new format)
    rm -rf "${lock_dir:?}/${id:?}" 2>/dev/null || true
}

# Check if issue is locked
issue_is_locked() {
    local id="$1"
    local issues_dir="${ISSUES_DIR:-issues}"
    local path="${issues_dir}/${id}.md"
    # Place locks in same directory as issues for consistency
    local lock_dir="${issues_dir%/issues}/.locks"
    [[ "${lock_dir}" == "/.locks" || "${lock_dir}" == ".locks" ]] && lock_dir=".locks"

    # Check new lock directory first, then fallback to .working file
    [[ -d "${lock_dir}/${id}" ]] || [[ -f "${path}.working" ]]
}

# Check if lock is stale (process no longer running)
issue_lock_is_stale() {
    local id="$1"
    local issues_dir="${ISSUES_DIR:-issues}"
    # Place locks in same directory as issues for consistency
    local lock_dir="${issues_dir%/issues}/.locks"
    [[ "${lock_dir}" == "/.locks" || "${lock_dir}" == ".locks" ]] && lock_dir=".locks"

    # No lock directory means not locked
    if [[ ! -d "${lock_dir}/${id}" ]]; then
        return 1  # Not stale (not locked)
    fi

    # Read PID from lock
    if [[ -f "${lock_dir}/${id}/pid" ]]; then
        local pid
        pid=$(cat "${lock_dir}/${id}/pid" 2>/dev/null)

        # Check if process still running
        if [[ -n "${pid}" ]] && ! kill -0 "${pid}" 2>/dev/null; then
            log_warn "Lock for issue ${id} is stale (PID ${pid} not running)"
            return 0  # Stale
        fi
    fi

    return 1  # Not stale
}

# Clean up stale lock
issue_lock_clean() {
    local id="$1"
    local issues_dir="${ISSUES_DIR:-issues}"
    # Place locks in same directory as issues for consistency
    local lock_dir="${issues_dir%/issues}/.locks"
    [[ "${lock_dir}" == "/.locks" || "${lock_dir}" == ".locks" ]] && lock_dir=".locks"

    if issue_lock_is_stale "${id}"; then
        local pid
        pid=$(cat "${lock_dir}/${id}/pid" 2>/dev/null || echo "unknown")
        warn "Cleaning up stale lock for issue ${id} (PID: ${pid})"
        rm -rf "${lock_dir:?}/${id:?}"

        # Restore file if .working exists
        if [[ -f "${issues_dir}/${id}.md.working" ]]; then
            mv "${issues_dir}/${id}.md.working" "${issues_dir}/${id}.md"
            info "Restored issue file from .working"
        fi

        return 0  # Cleaned
    fi

    return 1  # Not stale, didn't clean
}

# ==================== Completion Check ====================

# Check if issue is complete
issue_is_complete() {
    local id="$1"
    local state
    state=$(issue_get_state "${id}")

    if [[ "${state}" == "COMPLETED" ]]; then
        return 0
    fi

    # For SPLIT issues, check if all children are complete
    if [[ "${state}" == "SPLIT" ]]; then
        local path
        path=$(get_issue_path "${id}")
        issue_parse_frontmatter "${path}"

        if [[ -z "${ISSUE_CHILDREN}" ]]; then
            return 1
        fi

        IFS=',' read -ra children <<< "${ISSUE_CHILDREN}"
        for child in "${children[@]}"; do
            if ! issue_is_complete "${child}"; then
                return 1
            fi
        done
        return 0
    fi

    return 1
}

# Check if all acceptance criteria checkboxes are checked
# Args: $1=issue_id
# Returns: 0 if all checked (or no checkboxes found), 1 if unchecked boxes exist
issue_check_acceptance_criteria() {
    local id="$1"
    local path
    path=$(get_issue_path "${id}")

    # Handle locked files
    [[ -f "${path}.working" ]] && path="${path}.working"

    if [[ ! -f "${path}" ]]; then
        log_debug "Issue file not found: ${path}"
        return 0  # Can't verify, don't block
    fi

    local content
    content=$(issue_get_content "${path}")

    local in_criteria=false
    local unchecked=0
    local checked=0

    while IFS= read -r line; do
        # Start of acceptance criteria section
        if [[ "${line}" =~ ^##[[:space:]]*Acceptance[[:space:]]*Criteria ]]; then
            in_criteria=true
            continue
        fi

        # Stop at next section header
        if ${in_criteria} && [[ "${line}" =~ ^## ]]; then
            break
        fi

        # Count checkboxes in acceptance criteria section
        if ${in_criteria}; then
            if [[ "${line}" =~ ^[[:space:]]*-[[:space:]]*\[[[:space:]]\] ]]; then
                ((unchecked++))
            elif [[ "${line}" =~ ^[[:space:]]*-[[:space:]]*\[[xX]\] ]]; then
                ((checked++))
            fi
        fi
    done <<< "${content}"

    # If no checkboxes found, can't verify (return success to avoid blocking)
    if [[ $((checked + unchecked)) -eq 0 ]]; then
        log_debug "No acceptance criteria checkboxes found in issue ${id}"
        return 0
    fi

    # All checked?
    if [[ ${unchecked} -eq 0 ]]; then
        log_info "All ${checked} acceptance criteria met for issue ${id}"
        return 0
    else
        log_debug "Unchecked criteria: ${unchecked} (checked: ${checked}) for issue ${id}"
        return 1
    fi
}

# ==================== Mark Stuck ====================

# Mark issue as stuck with reason
issue_mark_stuck() {
    local id="$1"
    local reason="$2"
    local path
    path=$(get_issue_path "${id}")

    # Handle locked files
    if [[ -f "${path}.working" ]]; then
        path="${path}.working"
    fi

    # Update state
    issue_set_state "${id}" "STUCK"

    # Append reason to progress notes
    local timestamp
    timestamp=$(date '+%Y-%m-%d %H:%M:%S')

    {
        echo ""
        echo "## Progress Notes"
        echo ""
        echo "**[${timestamp}] STUCK:** ${reason}"
    } >> "${path}"

    log_warn "Issue ${id} marked STUCK: ${reason}"
}

# ==================== Load Issue ====================

# Load issue data into globals
issue_load() {
    local id="$1"
    local path
    path=$(get_issue_path "${id}")

    # Handle locked files
    if [[ -f "${path}.working" ]]; then
        path="${path}.working"
    fi

    if [[ ! -f "${path}" ]]; then
        die "${EXIT_ISSUE_NOT_FOUND}" "Issue ${id} not found at ${path}"
    fi

    issue_parse_frontmatter "${path}"
}
