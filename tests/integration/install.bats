#!/usr/bin/env bats
# Integration tests for barf installation

load '../helpers/test_helper'

setup() {
    # Create isolated home directory
    export ORIG_HOME="$HOME"
    export HOME=$(mktemp -d)
    export INSTALL_DIR="$HOME/.local/share/barf"
    export BIN_DIR="$HOME/.local/bin"
    export PROJECT_DIR=$(mktemp -d)
}

teardown() {
    export HOME="$ORIG_HOME"
    [[ -n "$PROJECT_DIR" && -d "$PROJECT_DIR" ]] && rm -rf "$PROJECT_DIR"
}

# ==================== Full Installation Workflow ====================

@test "integration: full install and init workflow" {
    # Run installer
    run "$BARF_ROOT/install.sh"
    [ "$status" -eq 0 ]

    # Verify installation
    [ -d "$INSTALL_DIR" ]
    [ -L "$BIN_DIR/barf" ]
    [ -x "$BIN_DIR/barf" ]

    # Use installed barf to init a project
    cd "$PROJECT_DIR"
    run "$BIN_DIR/barf" init
    [ "$status" -eq 0 ]
    [ -f ".barfrc" ]

    # Use installed barf for status
    run "$BIN_DIR/barf" status
    [ "$status" -eq 0 ]
}

@test "integration: installed barf version matches source" {
    "$BARF_ROOT/install.sh"

    source_version=$("$BARF_ROOT/src/barf" --version)
    installed_version=$("$BIN_DIR/barf" --version)

    [ "$source_version" = "$installed_version" ]
}

@test "integration: installed barf help works" {
    "$BARF_ROOT/install.sh"

    run "$BIN_DIR/barf" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"MODES"* ]]
    [[ "$output" == *"init"* ]]
}

@test "integration: reinstall overwrites cleanly" {
    # First install
    "$BARF_ROOT/install.sh"
    [ -L "$BIN_DIR/barf" ]

    # Second install (should succeed)
    run "$BARF_ROOT/install.sh"
    [ "$status" -eq 0 ]
    [ -L "$BIN_DIR/barf" ]
}

@test "integration: uninstall removes files" {
    # Install first
    "$BARF_ROOT/install.sh"
    [ -d "$INSTALL_DIR" ]
    [ -L "$BIN_DIR/barf" ]

    # Uninstall
    run "$BARF_ROOT/install.sh" --uninstall
    [ "$status" -eq 0 ]

    # Verify removed
    [ ! -d "$INSTALL_DIR" ]
    [ ! -L "$BIN_DIR/barf" ]
}

# ==================== Init from Installed Barf ====================

@test "integration: init from installed barf creates valid project" {
    "$BARF_ROOT/install.sh"

    cd "$PROJECT_DIR"
    "$BIN_DIR/barf" init

    # Verify complete structure
    [ -f ".barfrc" ]
    [ -d "issues" ]
    [ -d ".logs" ]
    [ -f "AGENTS.md" ]

    # Verify .barfrc is valid bash
    run bash -n .barfrc
    [ "$status" -eq 0 ]
}

@test "integration: project initialized from install works independently" {
    "$BARF_ROOT/install.sh"

    cd "$PROJECT_DIR"
    "$BIN_DIR/barf" init

    # Create an issue
    cat > issues/001.md <<'EOF'
---
id=001
title=Test
state=NEW
parent=
children=
created=2026-02-04
updated=2026-02-04
split_count=0
---
# Test
EOF

    # Status should work
    run "$BIN_DIR/barf" status --format=json
    [ "$status" -eq 0 ]
    total=$(echo "$output" | jq '.total_issues')
    [ "$total" -eq 1 ]
}

# ==================== Error Cases ====================

@test "integration: installed barf fails without init" {
    "$BARF_ROOT/install.sh"

    cd "$PROJECT_DIR"
    # Don't run init

    run "$BIN_DIR/barf" status
    [ "$status" -ne 0 ]
    [[ "$output" == *".barfrc"* ]] || [[ "$output" == *"init"* ]]
}

@test "integration: installed barf shows helpful error" {
    "$BARF_ROOT/install.sh"

    cd "$PROJECT_DIR"

    run "$BIN_DIR/barf" build
    [ "$status" -ne 0 ]
    [[ "$output" == *"barf init"* ]]
}
