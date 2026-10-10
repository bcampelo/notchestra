#!/bin/bash
# Fake executor agent for tests. Never calls a real AI.
#
# Usage: fake-executor.sh <prompt>
# Appends one line to $FAKE_EXECUTOR_FILE (default: fake-output.txt in the
# current directory) and prints a short summary.
#
# Env:
#   FAKE_EXECUTOR_FILE     file to create or change (relative to cwd)
#   FAKE_FILE_FROM_PROMPT  if 1, uses the first file after "Files you will probably touch: " in the
#                          prompt (orchestra tasks), falling back to FAKE_EXECUTOR_FILE
#   FAKE_TAG_WITH_PWD      if 1, the line also has the folder name, so two worktrees write
#                          different lines (to cause merge conflicts)
#   FAKE_RESOLVE_CONFLICTS if 1, removes git conflict marker lines from every file instead of
#                          appending (the "resolve the conflict" agent)
#   FAKE_LOG               appends "start <file>" and "end <file>" to this file (absolute path)
#   FAKE_SLEEP             seconds to sleep between start and end
#   FAKE_EXIT_CODE         exit with this code after doing the work (default 0)
#   FAKE_NO_CHANGES        if 1, does not touch any file (round without changes)
#   FAKE_SIDE_EFFECT       shell code run in the folder after the work (a tool folder, for example)
#   FAKE_TRANSIENT_FAILS   the first N calls fail with "error: $FAKE_TRANSIENT_MESSAGE" on stderr (default
#                          "dispatch failure"), exit 1, before doing anything. Counted in FAKE_TRANSIENT_STATE.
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

prompt="${1:-}"
file="${FAKE_EXECUTOR_FILE:-fake-output.txt}"
if [[ "${FAKE_FILE_FROM_PROMPT:-0}" == "1" ]]; then
    from_prompt=$(printf '%s\n' "$prompt" | sed -n 's/^Files you will probably touch: \([^,]*\).*/\1/p' | head -1)
    [[ -n "$from_prompt" ]] && file="$from_prompt"
fi

[[ -n "${FAKE_LOG:-}" ]] && echo "start $file" >> "$FAKE_LOG"
[[ -n "${FAKE_SLEEP:-}" ]] && sleep "$FAKE_SLEEP"

if [[ "${FAKE_RESOLVE_CONFLICTS:-0}" == "1" ]]; then
    for f in $(git ls-files 2>/dev/null); do
        if grep -q '^<<<<<<< ' "$f" 2>/dev/null; then
            grep -v -e '^<<<<<<< ' -e '^=======$' -e '^>>>>>>> ' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
            echo "Resolved $f."
        fi
    done
elif [[ "${FAKE_NO_CHANGES:-0}" != "1" ]]; then
    lines=0
    [[ -f "$file" ]] && lines=$(wc -l < "$file")
    tag=""
    [[ "${FAKE_TAG_WITH_PWD:-0}" == "1" ]] && tag=" $(basename "$PWD")"
    echo "line $((lines + 1))$tag" >> "$file"
fi

[[ -n "${FAKE_SIDE_EFFECT:-}" ]] && eval "$FAKE_SIDE_EFFECT"

echo "Fake executor received a prompt with ${#prompt} characters."
echo "fake-executor: working" >&2
echo "Changed $file."
[[ -n "${FAKE_LOG:-}" ]] && echo "end $file" >> "$FAKE_LOG"

exit "${FAKE_EXIT_CODE:-0}"
