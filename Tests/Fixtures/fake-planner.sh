#!/bin/bash
# Fake maestro (planning agent) for tests. Never calls a real AI.
#
# Usage: fake-planner.sh <prompt>
# Answers with a NOTCHESTRA_SCORE block. The default plan has three tasks: t1 and t2 are
# independent, t3 depends on both.
#
# Env:
#   FAKE_STATE_FILE    counter file of how many times it was called (optional)
#   FAKE_SCORE         JSON body of the block, instead of the default plan
#   FAKE_BROKEN_CALLS  the first N calls answer without a block (default 0)
#   FAKE_PROMPT_FILE   writes the last prompt to this file
#   FAKE_SIDE_EFFECT   shell code run in the project folder before answering (a maestro that
#                      changes files; it must not)
#   FAKE_EXIT_CODE     exit with this code after answering (default 0)
#
# Final review (the prompt asks for a NOTCHESTRA_VERDICT block):
#   FAKE_REVIEW_STATE      counter file of final reviews (default: $FAKE_STATE_FILE.reviews)
#   FAKE_REVIEW_APPROVE_AT review number that approves (default 1). 0 never approves.
#   FAKE_REVIEW_ISSUES     JSON list of issues when rejecting (default: one issue about a.txt)
#   FAKE_REVIEW_EXIT_CODE  exit with this code on reviews (default 0)
#   FAKE_REVIEW_PROMPT_FILE writes the last review prompt to this file
set -u

prompt="${1:-}"
state="${FAKE_STATE_FILE:-}"
count=1
if [[ -n "$state" ]]; then
    count=$(($(cat "$state" 2>/dev/null || echo 0) + 1))
    echo "$count" > "$state"
fi
[[ -n "${FAKE_PROMPT_FILE:-}" ]] && printf '%s' "$prompt" > "$FAKE_PROMPT_FILE"
[[ -n "${FAKE_SIDE_EFFECT:-}" ]] && eval "$FAKE_SIDE_EFFECT"

if [[ "$prompt" == *"<<<NOTCHESTRA_VERDICT"* ]]; then
    review_state="${FAKE_REVIEW_STATE:-${state:+$state.reviews}}"
    reviews=1
    if [[ -n "$review_state" ]]; then
        reviews=$(($(cat "$review_state" 2>/dev/null || echo 0) + 1))
        echo "$reviews" > "$review_state"
    fi
    [[ -n "${FAKE_REVIEW_PROMPT_FILE:-}" ]] && printf '%s' "$prompt" > "$FAKE_REVIEW_PROMPT_FILE"
    echo "fake-planner: reviewing" >&2
    approve_at="${FAKE_REVIEW_APPROVE_AT:-1}"
    if [[ "$approve_at" != "0" && "$reviews" -ge "$approve_at" ]]; then
        printf '%s\n' '<<<NOTCHESTRA_VERDICT' '{"approved": true, "summary": "The request is done.", "issues": []}' 'NOTCHESTRA_VERDICT>>>'
    else
        default_issues='[{"severity": "high", "description": "a.txt needs one more line", "file": "a.txt"}]'
        issues="${FAKE_REVIEW_ISSUES:-$default_issues}"
        printf '%s\n' '<<<NOTCHESTRA_VERDICT' "{\"approved\": false, \"summary\": \"Review $reviews found problems.\", \"issues\": $issues}" 'NOTCHESTRA_VERDICT>>>'
    fi
    exit "${FAKE_REVIEW_EXIT_CODE:-0}"
fi

echo "fake-planner: planning" >&2

if [[ "$count" -le "${FAKE_BROKEN_CALLS:-0}" ]]; then
    echo "Here is my plan, but I forgot the block on call $count."
    exit "${FAKE_EXIT_CODE:-0}"
fi

default='{"summary": "Two independent parts and one that joins them.", "tasks": [
 {"id": "t1", "title": "Create a.txt", "description": "Write a.txt.", "criteria": ["a.txt exists"], "kind": "code", "complexity": 1, "files": ["a.txt"]},
 {"id": "t2", "title": "Create b.txt", "description": "Write b.txt.", "criteria": ["b.txt exists"], "kind": "docs", "complexity": 1, "files": ["b.txt"]},
 {"id": "t3", "title": "Join them", "description": "Write c.txt.", "criteria": ["c.txt exists"], "dependsOn": ["t1", "t2"], "kind": "code", "complexity": 2, "files": ["c.txt"]}
]}'

echo "I split the request into tasks."
echo "<<<NOTCHESTRA_SCORE"
printf '%s\n' "${FAKE_SCORE:-$default}"
echo "NOTCHESTRA_SCORE>>>"
exit "${FAKE_EXIT_CODE:-0}"
