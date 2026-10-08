#!/bin/bash
# Generates the Xcode project with XcodeGen and builds the macOS app.
# Output: App/build/Build/Products/<Configuration>/Notchestra.app
# Usage: scripts/build-app.sh [Debug|Release]
set -euo pipefail
cd "$(dirname "$0")/.."

configuration="${1:-Debug}"

xcodegen generate --spec App/project.yml --quiet
xcodebuild \
    -project App/Notchestra.xcodeproj \
    -scheme Notchestra \
    -configuration "$configuration" \
    -destination "platform=macOS,arch=$(uname -m)" \
    -derivedDataPath App/build \
    -quiet \
    -skipPackagePluginValidation \
    build

echo "Built App/build/Build/Products/$configuration/Notchestra.app"
