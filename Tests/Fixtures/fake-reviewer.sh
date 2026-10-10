#!/bin/bash
# Fake reviewer agent for tests. Never calls a real AI.
#
# Usage: fake-reviewer.sh <prompt>
# Rejects until call number $FAKE_APPROVE_AT, then approves. Always ends with
# a valid NOTCHESTRA_VERDICT block.
#
# Env:
#   FAKE_STATE_FILE   counter file that tracks how many times it was called (required)
#   FAKE_APPROVE_AT   call number that approves (default 1). 0 never approves.
#   FAKE_OUTPUT_JSON  if 1, wraps the answer as {"result": "..."} like `claude --output-format json`
#   FAKE_DENIALS      with FAKE_OUTPUT_JSON=1, adds a permission_denials list with one refused Bash call
#   FAKE_BROKEN_CALLS the first N calls answer without a verdict block (default 0)
#   FAKE_ERROR_MESSAGE if set, fails with this message and exit code $FAKE_EXIT_CODE (default 1).
#                     With FAKE_OUTPUT_JSON=1 it prints {"is_error": true, "result": "<message>"}
#                     like `claude` does when the login expired; otherwise prints it to stderr.
#   FAKE_AGY_DENIED   if 1, answers like `agy -p --output-format json` when headless mode refused a
#                     tool: exit 0, empty "response", a denied_actions list and the notice on stderr.
#   FAKE_SIDE_EFFECT  shell code run in the project folder before answering, to simulate a reviewer
#                     that changes files (it must not). Example: 'echo x > notes.txt'.
#   FAKE_SLEEP        seconds to sleep after the side effect (to hit the timeout or cancel)
#   FAKE_TRANSIENT_FAILS the first N calls fail with "error: $FAKE_TRANSIENT_MESSAGE" on stderr (default
#                     "dispatch failure"), exit 1, before anything else. Counted in FAKE_TRANSIENT_STATE,
#                     not in FAKE_STATE_FILE.
set -u

# Service error of the CLI for the first $FAKE_TRANSIENT_FAILS calls (counted in $FAKE_TRANSIENT_STATE).
if [[ -n "${FAKE_TRANSIENT_FAILS:-}" ]]; then
    transient_state="${FAKE_TRANSIENT_STATE:?FAKE_TRANSIENT_STATE is required with FAKE_TRANSIENT_FAILS}"
    calls=$(($(cat "$transient_state" 2>/dev/null || echo 0) + 1))
    echo "$calls" > "$transient_state"
    if [[ "$calls" -le "$FAKE_TRANSIENT_FAILS" ]]; then
        echo "error: ${FAKE_TRANSIENT_MESSAGE:-dispatch failure}" >&2
        exit 1
    fi
fi

state="${FAKE_STATE_FILE:?FAKE_STATE_FILE is required}"
approve_at="${FAKE_APPROVE_AT:-1}"

count=$(($(cat "$state" 2>/dev/null || echo 0) + 1))
echo "$count" > "$state"

if [[ -n "${FAKE_SIDE_EFFECT:-}" ]]; then
    eval "$FAKE_SIDE_EFFECT"
fi
if [[ -n "${FAKE_SLEEP:-}" ]]; then
    sleep "$FAKE_SLEEP"
fi

if [[ -n "${FAKE_ERROR_MESSAGE:-}" ]]; then
    if [[ "${FAKE_OUTPUT_JSON:-0}" == "1" ]]; then
        printf '{"type": "result", "is_error": true, "result": "%s"}\n' "$FAKE_ERROR_MESSAGE"
    else
        echo "fake-reviewer: starting"
        echo "$FAKE_ERROR_MESSAGE" >&2
    fi
    exit "${FAKE_EXIT_CODE:-1}"
fi

if [[ "${FAKE_AGY_DENIED:-0}" == "1" ]]; then
    printf '{"conversation_id":"c1","status":"SUCCESS","response":"","num_turns":1,"denied_actions":[{"action":"command","display_name":"RunCommand"}]}\n'
    echo 'jetski: no output produced — a tool required the "command" permission that headless mode cannot prompt for, so it was auto-denied.' >&2
    exit 0
fi

if [[ "$count" -le "${FAKE_BROKEN_CALLS:-0}" ]]; then
    echo "I forgot the verdict block on call $count."
    exit 0
fi

if [[ "$approve_at" != "0" && "$count" -ge "$approve_at" ]]; then
    body='Looks good to me.
<<<NOTCHESTRA_VERDICT
{"approved": true, "summary": "All criteria met.", "issues": []}
NOTCHESTRA_VERDICT>>>'
else
    body="Review number $count found problems.
<<<NOTCHESTRA_VERDICT
{\"approved\": false, \"summary\": \"Attempt $count is incomplete.\", \"issues\": [{\"severity\": \"high\", \"description\": \"Missing empty list handling\", \"file\": \"Sources/X.swift\"}]}
NOTCHESTRA_VERDICT>>>"
fi

if [[ "${FAKE_OUTPUT_JSON:-0}" == "1" ]]; then
    # Escape backslashes, quotes and newlines for a JSON string.
    escaped=$(printf '%s' "$body" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | awk '{printf "%s\\n", $0}')
    denials=""
    if [[ "${FAKE_DENIALS:-0}" == "1" ]]; then
        denials=', "permission_denials": [{"tool_name": "Bash", "tool_use_id": "t1", "tool_input": {"command": "python3 app.py", "description": "Run it"}}]'
    fi
    printf '{"type": "result", "result": "%s"%s}\n' "$escaped" "$denials"
else
    printf '%s\n' "$body"
fi
