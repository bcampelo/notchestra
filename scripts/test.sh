#!/bin/bash
# Runs `swift test`, adding the Swift Testing search paths when only the
# Command Line Tools are active (no Xcode). See docs/decisoes/0003.
set -euo pipefail
cd "$(dirname "$0")/.."

dev_dir="${DEVELOPER_DIR:-$(xcode-select -p)}"
clt="/Library/Developer/CommandLineTools"
extra=()
if [[ "$dev_dir" == "$clt"* ]]; then
    fw="$clt/Library/Developer/Frameworks"
    lib="$clt/Library/Developer/usr/lib"
    extra=(-Xswiftc -F -Xswiftc "$fw"
           -Xlinker -rpath -Xlinker "$fw"
           -Xlinker -rpath -Xlinker "$lib")
fi

exec swift test ${extra[@]+"${extra[@]}"} "$@"
