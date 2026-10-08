#!/bin/bash
# Renders the island and main window screens with the debug demo (no agent is called).
# Usage: scripts/snapshots.sh [output dir] [screen name filter]
# Default output: docs/screens/fase-3
set -euo pipefail
cd "$(dirname "$0")/.."

out="${1:-docs/screens/fase-3}"
filter="${2:-}"
app="App/build/Build/Products/Debug/Notchestra.app/Contents/MacOS/Notchestra"
[[ -x "$app" ]] || scripts/build-app.sh >/dev/null

mkdir -p "$out"
abs_out="$(cd "$out" && pwd)"
args=(--snapshot-screens "$abs_out")
[[ -n "$filter" ]] && args+=(--snapshot-filter "$filter")
"$app" "${args[@]}"
ls -1 "$abs_out"
