#!/usr/bin/env bats
# Security tests for command validation
# Tests for issue #002 - Command injection vulnerability fix

load '../helpers/test_helper'

setup() {
    setup_test_env
    load_lib "errors"
    load_lib "log"
    load_lib "core"
}

teardown() {
    cleanup_test_env
}

# ==================== validate_test_command: Valid inputs ====================

@test "validate_test_command: accepts empty string (disabled)" {
    run validate_test_command ""
    [ "$status" -eq 0 ]
}

@test "validate_test_command: accepts 'bats tests/unit/*.bats'" {
    run validate_test_command "bats tests/unit/*.bats"
    [ "$status" -eq 0 ]
}

@test "validate_test_command: accepts 'npm test'" {
    run validate_test_command "npm test"
    [ "$status" -eq 0 ]
}

@test "validate_test_command: accepts 'npm run test'" {
    run validate_test_command "npm run test"
    [ "$status" -eq 0 ]
}

@test "validate_test_command: accepts 'npx jest'" {
    run validate_test_command "npx jest"
    [ "$status" -eq 0 ]
}

@test "validate_test_command: accepts 'pytest -v tests/'" {
    run validate_test_command "pytest -v tests/"
    [ "$status" -eq 0 ]
}

@test "validate_test_command: accepts 'make test'" {
    run validate_test_command "make test"
    [ "$status" -eq 0 ]
}

@test "validate_test_command: accepts 'cargo test'" {
    run validate_test_command "cargo test"
    [ "$status" -eq 0 ]
}

@test "validate_test_command: accepts 'go test ./...'" {
    run validate_test_command "go test ./..."
    [ "$status" -eq 0 ]
}

@test "validate_test_command: accepts 'yarn test'" {
    run validate_test_command "yarn test"
    [ "$status" -eq 0 ]
}

@test "validate_test_command: accepts 'pnpm test'" {
    run validate_test_command "pnpm test"
    [ "$status" -eq 0 ]
}

@test "validate_test_command: accepts 'mvn test'" {
    run validate_test_command "mvn test"
    [ "$status" -eq 0 ]
}

@test "validate_test_command: accepts 'gradle test'" {
    run validate_test_command "gradle test"
    [ "$status" -eq 0 ]
}

# ==================== validate_test_command: Whitelist rejections ====================

@test "validate_test_command: rejects 'rm -rf /'" {
    run validate_test_command "rm -rf /"
    [ "$status" -ne 0 ]
    [[ "$output" == *"non-whitelisted"* ]]
}

@test "validate_test_command: rejects 'curl evil.com'" {
    run validate_test_command "curl evil.com"
    [ "$status" -ne 0 ]
    [[ "$output" == *"non-whitelisted"* ]]
}

@test "validate_test_command: rejects 'bash script.sh'" {
    run validate_test_command "bash script.sh"
    [ "$status" -ne 0 ]
    [[ "$output" == *"non-whitelisted"* ]]
}

@test "validate_test_command: rejects 'sh -c command'" {
    run validate_test_command "sh -c command"
    [ "$status" -ne 0 ]
    [[ "$output" == *"non-whitelisted"* ]]
}

# ==================== validate_test_command: Metacharacter injection ====================

@test "validate_test_command: rejects semicolon chaining" {
    run validate_test_command "bats tests; rm -rf /"
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe"* ]]
}

@test "validate_test_command: rejects && chaining" {
    run validate_test_command "bats tests && curl evil.com"
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe"* ]]
}

@test "validate_test_command: rejects || chaining" {
    run validate_test_command "bats tests || malicious"
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe"* ]]
}

@test "validate_test_command: rejects pipe injection" {
    run validate_test_command "bats tests | tee /etc/passwd"
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe"* ]]
}

@test "validate_test_command: rejects \$() command substitution" {
    run validate_test_command 'bats $(rm -rf /)'
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe"* ]]
}

@test "validate_test_command: rejects backtick substitution" {
    run validate_test_command 'bats `id`'
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe"* ]]
}

@test "validate_test_command: rejects variable expansion \${}" {
    run validate_test_command 'bats ${HOME}'
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe"* ]]
}

@test "validate_test_command: rejects brace expansion" {
    run validate_test_command 'bats {a,b}'
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe"* ]]
}

@test "validate_test_command: rejects output redirection" {
    run validate_test_command 'bats tests > /etc/passwd'
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe"* ]]
}

@test "validate_test_command: rejects input redirection" {
    run validate_test_command 'bats tests < /etc/shadow'
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe"* ]]
}

# ==================== Integration: config validation ====================

@test "config validation rejects unsafe TEST_COMMAND" {
    setup_test_barfrc 'TEST_COMMAND="rm -rf /"'
    cd "$TEST_TMPDIR"
    run bash -c "source '$LIB_DIR/errors.sh'; source '$LIB_DIR/log.sh'; export LOG_FILE='$LOG_FILE'; source '$LIB_DIR/core.sh'; source '$LIB_DIR/config.sh'; load_config"
    [ "$status" -ne 0 ]
    [[ "$output" == *"Unsafe"* ]] || [[ "$output" == *"non-whitelisted"* ]]
}

@test "config validation accepts safe TEST_COMMAND" {
    setup_test_barfrc 'TEST_COMMAND="bats tests/unit/*.bats"'
    cd "$TEST_TMPDIR"
    run bash -c "source '$LIB_DIR/errors.sh'; source '$LIB_DIR/log.sh'; export LOG_FILE='$LOG_FILE'; source '$LIB_DIR/core.sh'; source '$LIB_DIR/config.sh'; load_config"
    [ "$status" -eq 0 ]
}

@test "config validation accepts empty TEST_COMMAND" {
    setup_test_barfrc 'TEST_COMMAND=""'
    cd "$TEST_TMPDIR"
    run bash -c "source '$LIB_DIR/errors.sh'; source '$LIB_DIR/log.sh'; export LOG_FILE='$LOG_FILE'; source '$LIB_DIR/core.sh'; source '$LIB_DIR/config.sh'; load_config"
    [ "$status" -eq 0 ]
}

# ==================== Regression: no eval for command execution ====================

@test "src/barf does not use eval for TEST_COMMAND" {
    # Verify eval is not used directly with TEST_COMMAND
    run grep -E 'eval.*\$\{?TEST_COMMAND' "$BARF_ROOT/src/barf"
    [ "$status" -ne 0 ]  # grep returns 1 when no match
}

# ==================== validate_issue_id: Valid inputs ====================

@test "validate_issue_id: accepts '001'" {
    run validate_issue_id "001"
    [ "$status" -eq 0 ]
}

@test "validate_issue_id: accepts '001-1' (sub-issue)" {
    run validate_issue_id "001-1"
    [ "$status" -eq 0 ]
}

@test "validate_issue_id: accepts '123-45'" {
    run validate_issue_id "123-45"
    [ "$status" -eq 0 ]
}

@test "validate_issue_id: accepts '999'" {
    run validate_issue_id "999"
    [ "$status" -eq 0 ]
}

# ==================== validate_issue_id: Path traversal attacks ====================

@test "validate_issue_id: rejects '../../../etc/passwd' (path traversal)" {
    run validate_issue_id "../../../etc/passwd"
    [ "$status" -ne 0 ]
    [[ "$output" == *"path traversal"* ]]
}

@test "validate_issue_id: rejects '../../.ssh/id_rsa' (directory escape)" {
    run validate_issue_id "../../.ssh/id_rsa"
    [ "$status" -ne 0 ]
    [[ "$output" == *"path traversal"* ]]
}

@test "validate_issue_id: rejects '..'" {
    run validate_issue_id ".."
    [ "$status" -ne 0 ]
    [[ "$output" == *"path traversal"* ]]
}

@test "validate_issue_id: rejects '../001'" {
    run validate_issue_id "../001"
    [ "$status" -ne 0 ]
    [[ "$output" == *"path traversal"* ]]
}

# ==================== validate_issue_id: Shell metacharacters ====================

@test "validate_issue_id: rejects '\$(rm -rf /)' (command substitution)" {
    run validate_issue_id '$(rm -rf /)'
    [ "$status" -ne 0 ]
    [[ "$output" == *"path traversal"* ]]  # / caught before $()
}

@test "validate_issue_id: rejects '\$(whoami)' (command substitution without slash)" {
    run validate_issue_id '$(whoami)'
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe characters"* ]]
}

@test "validate_issue_id: rejects '\`whoami\`' (backtick execution)" {
    run validate_issue_id '`whoami`'
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe characters"* ]]
}

@test "validate_issue_id: rejects 'foo; rm bar' (semicolon injection)" {
    run validate_issue_id 'foo; rm bar'
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe characters"* ]]
}

@test "validate_issue_id: rejects '001 && malicious' (command chaining)" {
    run validate_issue_id '001 && malicious'
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe characters"* ]]
}

@test "validate_issue_id: rejects '001|cat /etc/passwd' (pipe injection)" {
    run validate_issue_id '001|cat /etc/passwd'
    [ "$status" -ne 0 ]
    [[ "$output" == *"path traversal"* ]]  # / caught before |
}

@test "validate_issue_id: rejects '001|whoami' (pipe without slash)" {
    run validate_issue_id '001|whoami'
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe characters"* ]]
}

@test "validate_issue_id: rejects '\${HOME}' (variable expansion)" {
    run validate_issue_id '${HOME}'
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe characters"* ]]
}

# ==================== validate_issue_id: Path separators ====================

@test "validate_issue_id: rejects 'foo/bar' (forward slash)" {
    run validate_issue_id 'foo/bar'
    [ "$status" -ne 0 ]
    [[ "$output" == *"path traversal"* ]]
}

@test "validate_issue_id: rejects 'foo\\bar' (backslash)" {
    run validate_issue_id 'foo\bar'
    [ "$status" -ne 0 ]
    [[ "$output" == *"path traversal"* ]]
}

@test "validate_issue_id: rejects '/etc/passwd' (absolute path)" {
    run validate_issue_id '/etc/passwd'
    [ "$status" -ne 0 ]
    [[ "$output" == *"path traversal"* ]]
}

# ==================== validate_issue_id: Edge cases ====================

@test "validate_issue_id: rejects empty string" {
    run validate_issue_id ""
    [ "$status" -ne 0 ]
    [[ "$output" == *"cannot be empty"* ]]
}

@test "validate_issue_id: rejects ID over 100 characters" {
    local long_id
    long_id=$(printf '%0.s1' {1..101})
    run validate_issue_id "$long_id"
    [ "$status" -ne 0 ]
    [[ "$output" == *"too long"* ]]
}

@test "validate_issue_id: accepts ID with exactly 100 characters" {
    local max_id
    max_id=$(printf '%0.s1' {1..100})
    run validate_issue_id "$max_id"
    [ "$status" -eq 0 ]
}

@test "validate_issue_id: rejects newline injection" {
    run validate_issue_id $'001\nmalicious'
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe characters"* ]]
}

@test "validate_issue_id: rejects space character" {
    run validate_issue_id "001 002"
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe characters"* ]]
}

@test "validate_issue_id: rejects tab character" {
    run validate_issue_id $'001\t002'
    [ "$status" -ne 0 ]
    [[ "$output" == *"unsafe characters"* ]]
}

# ==================== validate_issue_id: Flexible format (accepted) ====================

@test "validate_issue_id: accepts 'feature-123'" {
    run validate_issue_id "feature-123"
    [ "$status" -eq 0 ]
}

@test "validate_issue_id: accepts 'abc'" {
    run validate_issue_id "abc"
    [ "$status" -eq 0 ]
}

@test "validate_issue_id: accepts 'PH1-S2-ASSET-SCHEMA-CRUD'" {
    run validate_issue_id "PH1-S2-ASSET-SCHEMA-CRUD"
    [ "$status" -eq 0 ]
}

@test "validate_issue_id: accepts 'my_issue_01'" {
    run validate_issue_id "my_issue_01"
    [ "$status" -eq 0 ]
}

@test "validate_issue_id: accepts '-leading-hyphen'" {
    run validate_issue_id "-leading-hyphen"
    [ "$status" -eq 0 ]
}

@test "validate_issue_id: accepts 'trailing-hyphen-'" {
    run validate_issue_id "trailing-hyphen-"
    [ "$status" -eq 0 ]
}

@test "validate_issue_id: accepts 'has.dot'" {
    run validate_issue_id "has.dot"
    [ "$status" -eq 0 ]
}
