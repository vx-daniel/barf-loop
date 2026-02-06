#!/usr/bin/env bats
# Unit tests for lib/config.sh

load '../helpers/test_helper'

setup() {
    setup_test_env
    # Don't load config yet - tests control when it loads
    load_lib "errors"
    load_lib "log"
}

teardown() {
    cleanup_test_env
}

# Helper to create test .barfrc
create_barfrc() {
    cat > "$TEST_TMPDIR/.barfrc" <<EOF
$1
EOF
}

# Config loading
@test "load_config sources .barfrc from current directory" {
    create_barfrc 'TEST_VAR="loaded"'
    cd "$TEST_TMPDIR"
    source "$LIB_DIR/config.sh"
    load_config
    [ "$TEST_VAR" = "loaded" ]
}

@test "load_config uses defaults from fixture" {
    setup_test_barfrc
    cd "$TEST_TMPDIR"
    source "$LIB_DIR/config.sh"
    load_config
    [ -n "$CONTEXT_USAGE_PERCENT" ]
}

@test "load_config sets CONTEXT_USAGE_PERCENT from fixture" {
    setup_test_barfrc
    cd "$TEST_TMPDIR"
    source "$LIB_DIR/config.sh"
    load_config
    [ "$CONTEXT_USAGE_PERCENT" -eq 75 ]
}

@test "load_config sets MAX_AUTO_SPLITS from fixture" {
    setup_test_barfrc
    cd "$TEST_TMPDIR"
    source "$LIB_DIR/config.sh"
    load_config
    [ "$MAX_AUTO_SPLITS" -eq 3 ]
}

@test "load_config fails without .barfrc" {
    cd "$TEST_TMPDIR"
    run bash -c "source '$LIB_DIR/errors.sh'; source '$LIB_DIR/log.sh'; export LOG_FILE='$LOG_FILE'; source '$LIB_DIR/config.sh'; load_config"
    [ "$status" -ne 0 ]
    [[ "$output" == *".barfrc"* ]]
}

# Config validation - fail fast
@test "validate_config fails on non-numeric CONTEXT_USAGE_PERCENT" {
    create_barfrc 'CONTEXT_USAGE_PERCENT="abc"'
    cd "$TEST_TMPDIR"
    run bash -c "source '$LIB_DIR/errors.sh'; source '$LIB_DIR/log.sh'; export LOG_FILE='$LOG_FILE'; source '$LIB_DIR/config.sh'; load_config"
    [ "$status" -ne 0 ]
}

@test "validate_config fails on CONTEXT_USAGE_PERCENT > 100" {
    create_barfrc 'CONTEXT_USAGE_PERCENT=150'
    cd "$TEST_TMPDIR"
    run bash -c "source '$LIB_DIR/errors.sh'; source '$LIB_DIR/log.sh'; export LOG_FILE='$LOG_FILE'; source '$LIB_DIR/config.sh'; load_config"
    [ "$status" -ne 0 ]
}

@test "validate_config fails on CONTEXT_USAGE_PERCENT < 1" {
    create_barfrc 'CONTEXT_USAGE_PERCENT=0'
    cd "$TEST_TMPDIR"
    run bash -c "source '$LIB_DIR/errors.sh'; source '$LIB_DIR/log.sh'; export LOG_FILE='$LOG_FILE'; source '$LIB_DIR/config.sh'; load_config"
    [ "$status" -ne 0 ]
}

@test "validate_config fails on non-numeric MAX_AUTO_SPLITS" {
    create_barfrc 'MAX_AUTO_SPLITS="many"'
    cd "$TEST_TMPDIR"
    run bash -c "source '$LIB_DIR/errors.sh'; source '$LIB_DIR/log.sh'; export LOG_FILE='$LOG_FILE'; source '$LIB_DIR/config.sh'; load_config"
    [ "$status" -ne 0 ]
}

@test "validate_config accepts valid config" {
    create_barfrc '
CONTEXT_USAGE_PERCENT=80
MAX_AUTO_SPLITS=5
PLAN_MODEL="opus"
BUILD_MODEL="sonnet"
'
    cd "$TEST_TMPDIR"
    run bash -c "source '$LIB_DIR/errors.sh'; source '$LIB_DIR/log.sh'; export LOG_FILE='$LOG_FILE'; source '$LIB_DIR/config.sh'; load_config"
    [ "$status" -eq 0 ]
}

@test "validate_config fails on ISSUES_DIR with trailing slash" {
    create_barfrc 'ISSUES_DIR="issues/"'
    cd "$TEST_TMPDIR"
    run bash -c "source '$LIB_DIR/errors.sh'; source '$LIB_DIR/log.sh'; export LOG_FILE='$LOG_FILE'; source '$LIB_DIR/config.sh'; load_config"
    [ "$status" -ne 0 ]
    [[ "$output" == *"trailing slash"* ]]
}

@test "validate_config fails on PLAN_DIR with trailing slash" {
    create_barfrc 'PLAN_DIR="plans/"'
    cd "$TEST_TMPDIR"
    run bash -c "source '$LIB_DIR/errors.sh'; source '$LIB_DIR/log.sh'; export LOG_FILE='$LOG_FILE'; source '$LIB_DIR/config.sh'; load_config"
    [ "$status" -ne 0 ]
    [[ "$output" == *"trailing slash"* ]]
}

# Model context limits
@test "MODEL_CONTEXT_LIMITS contains opus" {
    source "$LIB_DIR/config.sh"
    [ -n "${MODEL_CONTEXT_LIMITS[opus]}" ]
}

@test "MODEL_CONTEXT_LIMITS contains sonnet" {
    source "$LIB_DIR/config.sh"
    [ -n "${MODEL_CONTEXT_LIMITS[sonnet]}" ]
}

@test "MODEL_CONTEXT_LIMITS contains sonnet-1m with 1000000" {
    source "$LIB_DIR/config.sh"
    [ "${MODEL_CONTEXT_LIMITS[sonnet-1m]}" -eq 1000000 ]
}

# get_model_for_mode()
@test "get_model_for_mode returns PLAN_MODEL for plan" {
    setup_test_barfrc
    cd "$TEST_TMPDIR"
    source "$LIB_DIR/config.sh"
    load_config
    result=$(get_model_for_mode "plan")
    [ "$result" = "opus" ]
}

@test "get_model_for_mode returns BUILD_MODEL for build" {
    setup_test_barfrc
    cd "$TEST_TMPDIR"
    source "$LIB_DIR/config.sh"
    load_config
    result=$(get_model_for_mode "build")
    [ "$result" = "sonnet" ]
}

@test "get_model_for_mode uses default when model not set" {
    setup_test_barfrc 'PUSH_STRATEGY="manual"'
    cd "$TEST_TMPDIR"
    source "$LIB_DIR/config.sh"
    load_config
    result=$(get_model_for_mode "plan")
    [ -n "$result" ]
}

# get_context_threshold()
@test "get_context_threshold calculates percentage of model limit" {
    source "$LIB_DIR/config.sh"
    export CONTEXT_USAGE_PERCENT=75
    # sonnet has 200000 limit, 75% = 150000
    result=$(get_context_threshold "sonnet")
    [ "$result" -eq 150000 ]
}

@test "get_context_threshold handles sonnet-1m" {
    source "$LIB_DIR/config.sh"
    export CONTEXT_USAGE_PERCENT=75
    # sonnet-1m has 1000000 limit, 75% = 750000
    result=$(get_context_threshold "sonnet-1m")
    [ "$result" -eq 750000 ]
}

@test "get_context_threshold uses default for unknown model" {
    source "$LIB_DIR/config.sh"
    export CONTEXT_USAGE_PERCENT=50
    result=$(get_context_threshold "unknown-model")
    # Default 200000, 50% = 100000
    [ "$result" -eq 100000 ]
}

# Direct tests for get_model_context_limit
@test "get_model_context_limit returns 200000 for opus" {
    source "$LIB_DIR/config.sh"
    result=$(get_model_context_limit "opus")
    [ "$result" -eq 200000 ]
}

@test "get_model_context_limit returns 200000 for sonnet" {
    source "$LIB_DIR/config.sh"
    result=$(get_model_context_limit "sonnet")
    [ "$result" -eq 200000 ]
}

@test "get_model_context_limit returns 200000 for haiku" {
    source "$LIB_DIR/config.sh"
    result=$(get_model_context_limit "haiku")
    [ "$result" -eq 200000 ]
}

@test "get_model_context_limit returns 1000000 for sonnet-1m" {
    source "$LIB_DIR/config.sh"
    result=$(get_model_context_limit "sonnet-1m")
    [ "$result" -eq 1000000 ]
}

@test "get_model_context_limit returns default 200000 for unknown model" {
    source "$LIB_DIR/config.sh"
    result=$(get_model_context_limit "unknown-model")
    [ "$result" -eq 200000 ]
}
