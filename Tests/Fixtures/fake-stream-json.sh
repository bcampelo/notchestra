#!/bin/bash
# Fake stream-json agent for tests. Never calls a real AI.
#
# Usage: fake-stream-json.sh <prompt>
# Prints a file of stream-json events (one JSON object per line), like
# `claude -p --output-format stream-json --verbose` or `agy -p --output-format stream-json`.
#
# Env:
#   FAKE_EVENTS       events file (default stream-json/claude-review.jsonl next to this script)
#   FAKE_STATE_FILE   if set, counter file with the number of calls (the review-loop fixture sets it)
#   FAKE_LINE_DELAY   seconds to sleep between lines (to see the lines arrive one by one)
#   FAKE_EXIT_CODE    exit code (default 0)
set -u

dir="$(cd "$(dirname "$0")" && pwd)"
events="${FAKE_EVENTS:-$dir/stream-json/claude-review.jsonl}"

if [[ -n "${FAKE_STATE_FILE:-}" ]]; then
    count=$(($(cat "$FAKE_STATE_FILE" 2>/dev/null || echo 0) + 1))
    echo "$count" > "$FAKE_STATE_FILE"
fi

echo "fake-stream-json: starting" >&2
# `|| [[ -n $line ]]` keeps a last line without a newline (a stream cut in the middle).
while IFS= read -r line || [[ -n "$line" ]]; do
    printf '%s\n' "$line"
    if [[ -n "${FAKE_LINE_DELAY:-}" ]]; then sleep "$FAKE_LINE_DELAY"; fi
done < "$events"

exit "${FAKE_EXIT_CODE:-0}"
