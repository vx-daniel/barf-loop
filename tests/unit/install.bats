#!/usr/bin/env bats
# Unit tests for install.sh

load '../helpers/test_helper'

setup() {
    setup_test_env
    # Override install locations to temp directory
    export HOME="$TEST_TMPDIR/home"
    export INSTALL_DIR="$HOME/.local/share/barf"
    export BIN_DIR="$HOME/.local/bin"
    mkdir -p "$HOME"
}

teardown() {
    cleanup_test_env
}

# ==================== Prerequisites check ====================

@test "install.sh checks bash version" {
    # Source the install script functions
    source "$BARF_ROOT/install.sh" --source-only 2>/dev/null || true

    # This should pass on bash 4+
    if [[ "${BASH_VERSINFO[0]}" -ge 4 ]]; then
        run check_prereqs
        [ "$status" -eq 0 ]
    fi
}

@test "install.sh checks for jq" {
    source "$BARF_ROOT/install.sh" --source-only 2>/dev/null || true

    if command -v jq &>/dev/null; then
        run check_prereqs
        [ "$status" -eq 0 ]
    fi
}

# ==================== File installation ====================

@test "install.sh creates install directory" {
    source "$BARF_ROOT/install.sh" --source-only 2>/dev/null || true

    install_files
    [ -d "$INSTALL_DIR" ]
}

@test "install.sh copies src directory" {
    source "$BARF_ROOT/install.sh" --source-only 2>/dev/null || true

    install_files
    [ -d "$INSTALL_DIR/src" ]
    [ -f "$INSTALL_DIR/src/barf" ]
}

@test "install.sh copies lib directory" {
    source "$BARF_ROOT/install.sh" --source-only 2>/dev/null || true

    install_files
    [ -d "$INSTALL_DIR/src/lib" ]
    [ -f "$INSTALL_DIR/src/lib/errors.sh" ]
}

@test "install.sh copies prompts directory" {
    source "$BARF_ROOT/install.sh" --source-only 2>/dev/null || true

    install_files
    [ -d "$INSTALL_DIR/prompts" ]
}

@test "install.sh copies .barfrc.example" {
    source "$BARF_ROOT/install.sh" --source-only 2>/dev/null || true

    install_files
    [ -f "$INSTALL_DIR/.barfrc.example" ]
}

@test "install.sh makes barf executable" {
    source "$BARF_ROOT/install.sh" --source-only 2>/dev/null || true

    install_files
    [ -x "$INSTALL_DIR/src/barf" ]
}

# ==================== Symlink creation ====================

@test "install.sh creates bin directory" {
    source "$BARF_ROOT/install.sh" --source-only 2>/dev/null || true

    install_files
    install_symlink
    [ -d "$BIN_DIR" ]
}

@test "install.sh creates symlink" {
    source "$BARF_ROOT/install.sh" --source-only 2>/dev/null || true

    install_files
    install_symlink
    [ -L "$BIN_DIR/barf" ]
}

@test "install.sh symlink points to correct location" {
    source "$BARF_ROOT/install.sh" --source-only 2>/dev/null || true

    install_files
    install_symlink

    local target
    target=$(readlink "$BIN_DIR/barf")
    [[ "$target" == "$INSTALL_DIR/src/barf" ]]
}

@test "install.sh symlink is executable" {
    source "$BARF_ROOT/install.sh" --source-only 2>/dev/null || true

    install_files
    install_symlink
    [ -x "$BIN_DIR/barf" ]
}

# ==================== PATH detection ====================

@test "in_path returns 0 when directory in PATH" {
    source "$BARF_ROOT/install.sh" --source-only 2>/dev/null || true

    export PATH="/usr/bin:/usr/local/bin"
    run in_path "/usr/bin"
    [ "$status" -eq 0 ]
}

@test "in_path returns 1 when directory not in PATH" {
    source "$BARF_ROOT/install.sh" --source-only 2>/dev/null || true

    export PATH="/usr/bin:/usr/local/bin"
    run in_path "/nonexistent/path"
    [ "$status" -eq 1 ]
}

# ==================== Full installation ====================

@test "full installation creates working barf command" {
    source "$BARF_ROOT/install.sh" --source-only 2>/dev/null || true

    install_files
    install_symlink

    run "$BIN_DIR/barf" --version
    [ "$status" -eq 0 ]
    [[ "$output" == *"barf"* ]]
}

@test "full installation barf shows help" {
    source "$BARF_ROOT/install.sh" --source-only 2>/dev/null || true

    install_files
    install_symlink

    run "$BIN_DIR/barf" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"USAGE"* ]]
}
