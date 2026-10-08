#!/bin/bash
# Checks the step 8 integrations inside the real debug app: global shortcut, Dock icon only while a
# window is open, click on the island and the shortcut recorder in Ajustes. Plays the demo run (no agent
# is called) and uses a test shortcut kept in memory. Opens windows and takes focus for ~20 s.
# Quit any other running Notchestra first. Prints PASS/FAIL per step and exits with 1 on any failure.
set -euo pipefail
cd "$(dirname "$0")/.."

app="App/build/Build/Products/Debug/Notchestra.app/Contents/MacOS/Notchestra"
[[ -x "$app" ]] || scripts/build-app.sh >/dev/null
"$app" --check-integrations 2> >(grep -v '^20..-' >&2)
