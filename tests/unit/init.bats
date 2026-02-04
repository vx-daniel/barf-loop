#!/usr/bin/env bats
# Unit tests for barf init command

load '../helpers/test_helper'

setup() {
    setup_test_env
    # Create a clean project directory for init tests
    export PROJECT_DIR="$TEST_TMPDIR/project"
    mkdir -p "$PROJECT_DIR"
    cd "$PROJECT_DIR"

    # Point to the actual barf installation
    export BARF_INSTALL_DIR="$BARF_ROOT"
}

teardown() {
    cd "$BATS_TEST_DIRNAME"
    cleanup_test_env
}

# ==================== init_project tests ====================

@test "barf init creates .barfrc" {
    run "$BARF_ROOT/src/barf" init
    [ "$status" -eq 0 ]
    [ -f ".barfrc" ]
}

@test "barf init creates issues directory" {
    run "$BARF_ROOT/src/barf" init
    [ "$status" -eq 0 ]
    [ -d "issues" ]
}

@test "barf init creates .logs directory" {
    run "$BARF_ROOT/src/barf" init
    [ "$status" -eq 0 ]
    [ -d ".logs" ]
}

@test "barf init creates AGENTS.md" {
    run "$BARF_ROOT/src/barf" init
    [ "$status" -eq 0 ]
    [ -f "AGENTS.md" ]
}

@test "barf init creates issues/TEMPLATE.md" {
    run "$BARF_ROOT/src/barf" init
    [ "$status" -eq 0 ]
    [ -f "issues/TEMPLATE.md" ]
}

@test "barf init fails if .barfrc already exists" {
    touch ".barfrc"
    run "$BARF_ROOT/src/barf" init
    [ "$status" -ne 0 ]
    [[ "$output" == *"Already initialized"* ]] || [[ "$output" == *"already"* ]]
}

@test "barf init shows success message" {
    run "$BARF_ROOT/src/barf" init
    [ "$status" -eq 0 ]
    [[ "$output" == *"initialized"* ]] || [[ "$output" == *"success"* ]]
}

@test "barf init shows next steps" {
    run "$BARF_ROOT/src/barf" init
    [ "$status" -eq 0 ]
    [[ "$output" == *"Next steps"* ]] || [[ "$output" == *"barf status"* ]]
}

# ==================== .barfrc validation tests ====================

@test "barf status fails without .barfrc" {
    # Clean directory, no .barfrc
    run "$BARF_ROOT/src/barf" status
    [ "$status" -ne 0 ]
    [[ "$output" == *".barfrc"* ]] || [[ "$output" == *"not found"* ]] || [[ "$output" == *"init"* ]]
}

@test "barf build fails without .barfrc" {
    run "$BARF_ROOT/src/barf" build
    [ "$status" -ne 0 ]
    [[ "$output" == *".barfrc"* ]] || [[ "$output" == *"not found"* ]] || [[ "$output" == *"init"* ]]
}

@test "barf plan fails without .barfrc" {
    run "$BARF_ROOT/src/barf" plan
    [ "$status" -ne 0 ]
    [[ "$output" == *".barfrc"* ]] || [[ "$output" == *"not found"* ]] || [[ "$output" == *"init"* ]]
}

@test "barf status works after init" {
    "$BARF_ROOT/src/barf" init
    run "$BARF_ROOT/src/barf" status
    [ "$status" -eq 0 ]
}

# ==================== .barfrc content tests ====================

@test ".barfrc contains ISSUES_DIR setting" {
    "$BARF_ROOT/src/barf" init
    grep -q "ISSUES_DIR" .barfrc
}

@test ".barfrc contains MODEL settings" {
    "$BARF_ROOT/src/barf" init
    grep -q "MODEL" .barfrc
}

@test ".barfrc is valid bash" {
    "$BARF_ROOT/src/barf" init
    run bash -n .barfrc
    [ "$status" -eq 0 ]
}
