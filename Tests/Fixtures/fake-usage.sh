#!/bin/bash
# Fake usage command for tests (stands in for `agy -p /usage` and `kiro-cli chat --no-interactive /usage`).
# Never calls a real CLI.
#
# Env:
#   FAKE_USAGE_FILE   file printed on stdout (required unless FAKE_EXIT_CODE is set)
#   FAKE_ARGS_FILE    if set, the arguments are written there, one per line
#   FAKE_EXIT_CODE    exit with this code after printing FAKE_ERROR_MESSAGE on stderr
#   FAKE_SLEEP        seconds to sleep before answering
set -u
if [[ -n "${FAKE_ARGS_FILE:-}" ]]; then printf '%s\n' "$@" > "$FAKE_ARGS_FILE"; fi
if [[ -n "${FAKE_SLEEP:-}" ]]; then sleep "$FAKE_SLEEP"; fi
if [[ -n "${FAKE_EXIT_CODE:-}" ]]; then
    echo "${FAKE_ERROR_MESSAGE:-failed}" >&2
    exit "$FAKE_EXIT_CODE"
fi
cat "${FAKE_USAGE_FILE:?FAKE_USAGE_FILE is required}"
