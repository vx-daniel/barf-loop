#!/bin/bash

# Fallback to system-installed bats if not found in local node_modules
if [[ ! -f "${BATS_BIN}" ]]; then
    BATS_BIN="bats"
fi

run_tests() {
    local test_dir=$1
    echo "--- Running ${test_dir} tests ---"
    if ! command -v "${BATS_BIN}" &> /dev/null; then
        echo "Error: bats is not installed or found in PATH. Please install it." >&2
        exit 1
    fi
    # Run all .bats files in the specified directory
    "${BATS_BIN}" "${test_dir}"/*.bats
}


#!/bin/bash
run_shellcheck() {
    find src -name "*.sh" -o -name "barf" | while read -r file; do
        echo "Checking ${file}..."
        shellcheck "${file}" || exit 1
    done
}


# Main logic to handle arguments
case "$1" in
    shellcheck)
        run_shellcheck
        ;;
    unit)
        run_tests "tests/unit"
        ;;
    integration)
        run_tests "tests/integration"
        ;;
    all|*)
        # Default to running all tests if no argument or "all" is provided
        run_shellcheck
        echo " ----------------------------------------"
        run_tests "tests/unit"
        echo " ----------------------------------------"
        run_tests "tests/integration"
        ;;
esac

# Exit with the status of the last command (important for CI systems)
exit $?
