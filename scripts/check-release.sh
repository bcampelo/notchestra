#!/bin/bash
# Quick checks of the release files, without building nor writing anything in the repository:
# scripts/release.sh parses, the Homebrew cask is valid Ruby with the fields release.sh rewrites,
# and the DMG background has the 1x and 2x sizes of the DMG window (640 x 400).
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { echo "FAIL: $*" >&2; exit 1; }

bash -n scripts/release.sh || fail "scripts/release.sh does not parse"

cask=packaging/homebrew/notchestra.rb
ruby -c "$cask" >/dev/null || fail "$cask is not valid Ruby"
for pattern in '^  version "[0-9.]*"$' '^  sha256 ' '^  release_url = "' '^  url "#\{release_url\}/Notchestra-#\{version\}.dmg"$' '^  app "Notchestra.app"$'; do
    grep -Eq "$pattern" "$cask" || fail "$cask has no line matching $pattern"
done
project_version="$(awk -F'"' '/MARKETING_VERSION:/ { print $2; exit }' App/project.yml)"
[[ -n "$project_version" ]] || fail "MARKETING_VERSION not found in App/project.yml"

size() { sips -g pixelWidth -g pixelHeight "$1" | awk '/pixel/ { printf "%s ", $2 }'; }
[[ "$(size packaging/dmg/background.png)" == "640 400 " ]] || fail "packaging/dmg/background.png is not 640 x 400"
[[ "$(size packaging/dmg/background@2x.png)" == "1280 800 " ]] || fail "packaging/dmg/background@2x.png is not 1280 x 800"

echo "release files OK (version $project_version)"
