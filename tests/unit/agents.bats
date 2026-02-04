#!/usr/bin/env bats
# Unit tests for lib/agents.sh

load '../helpers/test_helper'

setup() {
    setup_test_env
    export AGENTS_FILE="$TEST_TMPDIR/AGENTS.md"
    load_lib "errors"
    load_lib "log"
    load_lib "agents"
}

teardown() {
    cleanup_test_env
}

@test "agents_ensure_exists creates AGENTS.md if missing" {
    [ ! -f "$AGENTS_FILE" ]
    agents_ensure_exists
    [ -f "$AGENTS_FILE" ]
}

@test "agents_ensure_exists does not overwrite existing file" {
    echo "# Custom Content" > "$AGENTS_FILE"
    agents_ensure_exists
    grep -q "Custom Content" "$AGENTS_FILE"
}

@test "agents_ensure_exists creates file with header" {
    agents_ensure_exists
    grep -q "Operational Guide" "$AGENTS_FILE"
}

@test "agents_ensure_exists creates file with build section" {
    agents_ensure_exists
    grep -q "Build Commands" "$AGENTS_FILE"
}

@test "agents_ensure_exists creates file with validation section" {
    agents_ensure_exists
    grep -q "Validation" "$AGENTS_FILE"
}
