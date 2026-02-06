#!/usr/bin/env bats
# Unit tests for completion verification

load '../helpers/test_helper'

setup() {
    setup_test_env
    load_lib "errors"
    load_lib "log"
    load_lib "core"
    load_lib "config"
    load_lib "issue"
}

teardown() {
    cleanup_test_env
}

# ==================== Acceptance Criteria Checking ====================

@test "issue_check_acceptance_criteria returns 0 when all boxes checked" {
    cat > "$ISSUES_DIR/001.md" <<'EOF'
---
id=001
title=Test
state=IN_PROGRESS
parent=
children=
split_count=0
---

# Test Issue

## Acceptance Criteria

- [x] First criterion
- [x] Second criterion
- [x] Third criterion

## Other Section
EOF

    run issue_check_acceptance_criteria "001"
    [ "$status" -eq 0 ]
}

@test "issue_check_acceptance_criteria returns 1 when unchecked boxes exist" {
    cat > "$ISSUES_DIR/002.md" <<'EOF'
---
id=002
title=Test
state=IN_PROGRESS
parent=
children=
split_count=0
---

# Test Issue

## Acceptance Criteria

- [x] First criterion
- [ ] Unchecked criterion
- [x] Third criterion
EOF

    run issue_check_acceptance_criteria "002"
    [ "$status" -eq 1 ]
}

@test "issue_check_acceptance_criteria returns 0 when no checkboxes (can't verify)" {
    cat > "$ISSUES_DIR/003.md" <<'EOF'
---
id=003
title=Test
state=IN_PROGRESS
parent=
children=
split_count=0
---

# Test Issue

## Acceptance Criteria

1. First criterion
2. Second criterion
EOF

    run issue_check_acceptance_criteria "003"
    [ "$status" -eq 0 ]  # Can't verify, so allow
}

@test "issue_check_acceptance_criteria handles uppercase X" {
    cat > "$ISSUES_DIR/004.md" <<'EOF'
---
id=004
title=Test
state=IN_PROGRESS
parent=
children=
split_count=0
---

# Test Issue

## Acceptance Criteria

- [X] Uppercase check
- [x] Lowercase check
EOF

    run issue_check_acceptance_criteria "004"
    [ "$status" -eq 0 ]
}

@test "issue_check_acceptance_criteria only checks acceptance criteria section" {
    cat > "$ISSUES_DIR/005.md" <<'EOF'
---
id=005
title=Test
state=IN_PROGRESS
parent=
children=
split_count=0
---

# Test Issue

## Other Section

- [ ] Unchecked in other section (should be ignored)

## Acceptance Criteria

- [x] All criteria met

## Another Section

- [ ] Also ignored
EOF

    run issue_check_acceptance_criteria "005"
    [ "$status" -eq 0 ]
}

@test "issue_check_acceptance_criteria handles indented checkboxes" {
    cat > "$ISSUES_DIR/006.md" <<'EOF'
---
id=006
title=Test
state=IN_PROGRESS
parent=
children=
split_count=0
---

# Test Issue

## Acceptance Criteria

- [x] First criterion
  - [x] Nested criterion
    - [ ] Deeply nested unchecked
EOF

    run issue_check_acceptance_criteria "006"
    [ "$status" -eq 1 ]  # Unchecked exists
}

@test "issue_check_acceptance_criteria returns 0 for missing file" {
    run issue_check_acceptance_criteria "nonexistent"
    [ "$status" -eq 0 ]  # Can't verify, don't block
}

@test "issue_check_acceptance_criteria handles locked .working files" {
    cat > "$ISSUES_DIR/007.md.working" <<'EOF'
---
id=007
title=Test
state=IN_PROGRESS
parent=
children=
split_count=0
---

# Test Issue

## Acceptance Criteria

- [x] All checked
EOF

    run issue_check_acceptance_criteria "007"
    [ "$status" -eq 0 ]
}

# ==================== Mixed Cases ====================

@test "issue_check_acceptance_criteria with all unchecked boxes" {
    cat > "$ISSUES_DIR/008.md" <<'EOF'
---
id=008
title=Test
state=IN_PROGRESS
parent=
children=
split_count=0
---

# Test Issue

## Acceptance Criteria

- [ ] First
- [ ] Second
- [ ] Third
EOF

    run issue_check_acceptance_criteria "008"
    [ "$status" -eq 1 ]
}

@test "issue_check_acceptance_criteria with no acceptance criteria section" {
    cat > "$ISSUES_DIR/009.md" <<'EOF'
---
id=009
title=Test
state=IN_PROGRESS
parent=
children=
split_count=0
---

# Test Issue

## Description

Just some text, no acceptance criteria section
EOF

    run issue_check_acceptance_criteria "009"
    [ "$status" -eq 0 ]  # No section = can't verify = allow
}
