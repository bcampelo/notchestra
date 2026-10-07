#!/bin/bash
# Fake executor agent for tests. Never calls a real AI.
#
# Usage: fake-executor.sh <prompt>
# Appends one line to $FAKE_EXECUTOR_FILE (default: fake-output.txt in the
# current directory) and prints a short summary.
#
# Env:
#   FAKE_EXECUTOR_FILE  file to create or change (relative to cwd)
#   FAKE_EXIT_CODE      exit with this code after doing the work (default 0)
set -u

prompt="${1:-}"
file="${FAKE_EXECUTOR_FILE:-fake-output.txt}"

lines=0
[[ -f "$file" ]] && lines=$(wc -l < "$file")
echo "line $((lines + 1))" >> "$file"

echo "Fake executor received a prompt with ${#prompt} characters."
echo "fake-executor: working" >&2
echo "Changed $file."

exit "${FAKE_EXIT_CODE:-0}"
