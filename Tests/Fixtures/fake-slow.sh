#!/bin/bash
# Fake agent that sleeps, to test timeout and cancellation.
#
# Env:
#   FAKE_SLEEP        seconds to sleep (default 30)
#   FAKE_PID_FILE     if set, writes the pid of this script there
#   FAKE_IGNORE_TERM  if 1, ignores SIGTERM so only SIGKILL stops it
set -u

if [[ -n "${FAKE_PID_FILE:-}" ]]; then
    echo $$ > "$FAKE_PID_FILE"
fi
if [[ "${FAKE_IGNORE_TERM:-0}" == "1" ]]; then
    trap '' TERM
fi

echo "fake-slow: sleeping ${FAKE_SLEEP:-30}s"
sleep "${FAKE_SLEEP:-30}"
echo "fake-slow: done"
