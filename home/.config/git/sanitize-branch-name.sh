#!/usr/bin/env bash
# Usage: echo "some name" | sanitize-branch-name
#    or: sanitize-branch-name "some name"
set -eu

input="${1:-$(cat)}"
echo "$input" | sed 's/ /-/g'
