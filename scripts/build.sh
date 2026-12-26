#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
bin_dir="$(swift build -c release --show-bin-path)"
stage="$(mktemp -d "$PWD/.build/glint-app.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
bundle="$stage/Glint.app"
iconset="$stage/Glint.iconset"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$iconset"
cp "$bin_dir/Glint" "$bundle/Contents/MacOS/Glint"
cp Resources/Info.plist "$bundle/Contents/Info.plist"
if [[ -f Resources/AppIcon.png ]]; then
    cp Resources/AppIcon.png "$stage/master.png"
    cp Resources/AppIcon.png "$bundle/Contents/Resources/AppIcon.png"
else
    "$bin_dir/Glint" --render-icon "$stage/master.png"
fi
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$stage/master.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    doubled=$(( size * 2 ))
    sips -z "$doubled" "$doubled" "$stage/master.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$bundle/Contents/Resources/Glint.icns"

sign_identity="${GLINT_CODESIGN_IDENTITY:-}"
if [[ -z "$sign_identity" ]]; then
    if security find-identity -v -p codesigning 2>/dev/null | grep -q '"Glint Local Dev"'; then
        sign_identity="Glint Local Dev"
    else
        sign_identity="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development:/ {print $2; exit}')"
    fi
fi
if [[ -n "$sign_identity" ]]; then
    codesign --force --deep --sign "$sign_identity" "$bundle"
    printf 'Signed with persistent identity: %s\n' "$sign_identity"
else
    codesign --force --sign - "$bundle"
    printf 'Signed ad-hoc (run scripts/setup-signing.sh once so macOS remembers Screen Recording permission across rebuilds)\n'
fi
codesign --verify --strict "$bundle"
if [[ -e Glint.app ]]; then mv Glint.app "$stage/previous"; fi
if ! mv "$bundle" Glint.app; then
    if [[ -e "$stage/previous" ]]; then mv "$stage/previous" Glint.app; fi
    exit 1
fi
printf 'Built %s/Glint.app\n' "$PWD"
