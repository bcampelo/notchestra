#!/bin/bash
# Opens real terminal sessions with the fake interactive agent (Tests/Fixtures/fake-interactive.sh,
# no AI is called) in an off-screen window and drives them with synthetic keys and the session actions.
# Prints PASS/FAIL per step and exits with 1 on any failure. Takes focus for a few seconds.
set -euo pipefail
cd "$(dirname "$0")/.."

app="App/build/Build/Products/Debug/Notchestra.app/Contents/MacOS/Notchestra"
[[ -x "$app" ]] || scripts/build-app.sh >/dev/null
"$app" --check-sessions "$(pwd)" 2> >(grep -v '^20..-' >&2)
