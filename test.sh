#!/bin/bash
find src -name "*.sh" -o -name "barf" | while read -r file; do
    echo "Checking $file..."
    shellcheck "$file" || exit 1
done