#!/bin/bash
# Builds Notchestra in Release and packs it in a DMG with the mascot background.
#
# Signs the app and the DMG when NOTCHESTRA_SIGN_IDENTITY is set (a "Developer ID Application"
# certificate in the keychain, hardened runtime) and notarizes the DMG with `xcrun notarytool`
# when NOTCHESTRA_NOTARY_PROFILE is set too (a profile saved by `notarytool store-credentials`).
# Without them it makes an unsigned DMG and says what is missing. See docs/LANCAMENTO.md.
#
# Output (dist/ is not committed):
#   dist/Notchestra-<version>.dmg
#   dist/notchestra.rb   the Homebrew cask with this version and sha256, ready for the tap
#
# Environment:
#   NOTCHESTRA_SIGN_IDENTITY   "Developer ID Application: Nome (TEAMID)"
#   NOTCHESTRA_NOTARY_PROFILE  keychain profile of notarytool
#   NOTCHESTRA_RELEASE_URL     where the DMG will be downloaded from, without the file name
#                              (default: the GitHub release of the version, see the cask)
#   NOTCHESTRA_DMG_LAYOUT=0    skip the Finder layout (window size, icon places, background);
#                              the DMG still has the app, the Applications link and the background file
#   NOTCHESTRA_SKIP_BUILD=1    use the app already built in App/build (Release)
#
# The background is packaging/dmg/background.png (+ @2x), drawn by the app:
#   App/build/Build/Products/Debug/Notchestra.app/Contents/MacOS/Notchestra --render-dmg-background "$PWD/packaging/dmg"
set -euo pipefail
cd "$(dirname "$0")/.."

identity="${NOTCHESTRA_SIGN_IDENTITY:-}"
notary="${NOTCHESTRA_NOTARY_PROFILE:-}"
version="$(awk -F'"' '/MARKETING_VERSION:/ { print $2; exit }' App/project.yml)"
[[ -n "$version" ]] || { echo "error: MARKETING_VERSION not found in App/project.yml" >&2; exit 1; }
built="App/build/Build/Products/Release/Notchestra.app"
dist="dist"
dmg="$dist/Notchestra-$version.dmg"
volume="Notchestra"
missing=()

# Window of the DMG and icon centers, the same as DMGBackgroundView (640 x 400).
window_w=640
window_h=400
app_x=170
apps_x=470
icons_y=250

work="$(mktemp -d)"
mountpoint=""
cleanup() {
    if [[ -n "$mountpoint" && -d "$mountpoint" ]]; then
        hdiutil detach "$mountpoint" -quiet -force >/dev/null 2>&1 || true
    fi
    rm -rf "$work"
}
trap cleanup EXIT

# 1. Build
if [[ "${NOTCHESTRA_SKIP_BUILD:-0}" != "1" ]]; then
    echo "==> Build Release $version"
    scripts/build-app.sh Release
fi
[[ -d "$built" ]] || { echo "error: $built not found" >&2; exit 1; }

staging="$work/staging"
mkdir -p "$staging/.background"
ditto "$built" "$staging/Notchestra.app"
ln -s /Applications "$staging/Applications"

# 2. Background (1x and 2x in one TIFF, so Finder picks the sharp one on Retina)
background="$staging/.background/background.tiff"
tiffutil -cathidpicheck packaging/dmg/background.png packaging/dmg/background@2x.png -out "$background" >/dev/null

# 3. Signing
if [[ -n "$identity" ]]; then
    echo "==> Signing with $identity"
    app="$staging/Notchestra.app"
    # Inside out: nested code first, then the app (no --deep, as Apple recommends).
    while IFS= read -r -d '' item; do
        codesign --force --options runtime --timestamp --sign "$identity" "$item"
    done < <(find "$app/Contents" \( -name "*.framework" -o -name "*.dylib" -o -name "*.xpc" -o -name "*.appex" \) -print0 2>/dev/null)
    codesign --force --options runtime --timestamp --sign "$identity" "$app"
    codesign --verify --strict --verbose=2 "$app"
else
    missing+=("NOTCHESTRA_SIGN_IDENTITY: o app e o DMG não foram assinados (o Gatekeeper bloqueia na primeira abertura).")
fi

# 4. DMG
echo "==> DMG"
mkdir -p "$dist"
rw="$work/rw.dmg"
hdiutil create -quiet -volname "$volume" -srcfolder "$staging" -fs HFS+ -format UDRW -ov "$rw"
mountpoint="$work/mount"
mkdir -p "$mountpoint"
hdiutil attach -quiet -readwrite -noverify -noautoopen -mountpoint "$mountpoint" "$rw"

layout_done=0
if [[ "${NOTCHESTRA_DMG_LAYOUT:-1}" != "0" ]]; then
    # Finder writes the .DS_Store with the window, the icons and the background. Needs a logged in
    # session and permission for the terminal to control Finder; up to 60 s, then without it.
    osascript >"$work/layout.log" 2>&1 <<EOF &
tell application "Finder"
    set dmgFolder to (POSIX file "$mountpoint" as alias)
    open dmgFolder
    set theWindow to container window of dmgFolder
    set current view of theWindow to icon view
    set toolbar visible of theWindow to false
    set statusbar visible of theWindow to false
    set bounds of theWindow to {200, 120, $((200 + window_w)), $((120 + window_h))}
    set viewOptions to icon view options of theWindow
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 112
    set text size of viewOptions to 13
    set background picture of viewOptions to (POSIX file "$mountpoint/.background/background.tiff" as alias)
    set position of item "Notchestra.app" of dmgFolder to {$app_x, $icons_y}
    set position of item "Applications" of dmgFolder to {$apps_x, $icons_y}
    update dmgFolder without registering applications
    delay 1
    close theWindow
end tell
EOF
    layout_pid=$!
    for _ in $(seq 1 60); do
        kill -0 "$layout_pid" 2>/dev/null || break
        sleep 1
    done
    if kill -0 "$layout_pid" 2>/dev/null; then
        kill "$layout_pid" 2>/dev/null || true
        { wait "$layout_pid"; } 2>/dev/null || true
        echo "warning: Finder did not answer in 60 s; DMG without the window layout" >&2
    elif wait "$layout_pid"; then
        layout_done=1
    else
        echo "warning: Finder layout failed: $(tail -1 "$work/layout.log")" >&2
    fi
fi
[[ "$layout_done" == "1" ]] || missing+=("Layout do Finder: a janela do DMG abre sem o fundo e sem as posições (rode num Mac logado e permita o Terminal controlar o Finder).")

rm -rf "$mountpoint/.fseventsd"
chmod -Rf go-w "$mountpoint" 2>/dev/null || true
sync
hdiutil detach "$mountpoint" -quiet
mountpoint=""
rm -f "$dmg"
hdiutil convert -quiet "$rw" -format UDZO -imagekey zlib-level=9 -o "$dmg"

if [[ -n "$identity" ]]; then
    codesign --force --timestamp --sign "$identity" "$dmg"
fi

# 5. Notarization
if [[ -n "$notary" && -n "$identity" ]]; then
    echo "==> Notarizing with the profile $notary"
    xcrun notarytool submit "$dmg" --keychain-profile "$notary" --wait
    xcrun stapler staple "$dmg"
    xcrun stapler validate "$dmg"
elif [[ -n "$notary" ]]; then
    missing+=("Notarização pulada: precisa de NOTCHESTRA_SIGN_IDENTITY além de NOTCHESTRA_NOTARY_PROFILE.")
else
    missing+=("NOTCHESTRA_NOTARY_PROFILE: o DMG não foi notarizado.")
fi

# 6. Cask with this version and checksum
sha="$(shasum -a 256 "$dmg" | awk '{ print $1 }')"
cask="$dist/notchestra.rb"
sed -e "s|^  version \".*\"|  version \"$version\"|" \
    -e "s|^  sha256 .*|  sha256 \"$sha\"|" \
    packaging/homebrew/notchestra.rb >"$cask"
if [[ -n "${NOTCHESTRA_RELEASE_URL:-}" ]]; then
    base="${NOTCHESTRA_RELEASE_URL%/}"
    sed -i '' -e "s|^  release_url = .*|  release_url = \"$base\"|" "$cask"
fi

echo
echo "DMG:  $dmg"
echo "      sha256 $sha"
echo "Cask: $cask"
if (( ${#missing[@]} > 0 )); then
    echo
    echo "Falta (docs/LANCAMENTO.md):"
    for item in "${missing[@]}"; do echo "  - $item"; done
fi
