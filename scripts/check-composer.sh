#!/bin/bash
# Drives the composer of a demo window with synthetic mouse and keyboard events (no agent is called).
# Prints PASS/FAIL per step and exits with 1 on any failure. Takes focus for a few seconds.
set -euo pipefail
cd "$(dirname "$0")/.."

app="App/build/Build/Products/Debug/Notchestra.app/Contents/MacOS/Notchestra"
[[ -x "$app" ]] || scripts/build-app.sh >/dev/null
"$app" --check-composer 2> >(grep -v '^20..-' >&2)
