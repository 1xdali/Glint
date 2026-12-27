#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

output="$PWD/Glint.app"
if [[ "${1:-}" == --distribution ]]; then
    output="$PWD/.build/distribution/Glint.app"
    mkdir -p "$(dirname "$output")"
    minimum_macos="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Resources/Info.plist)"
    for arch in arm64 x86_64; do
        swift build -c release --triple "$arch-apple-macosx$minimum_macos"
    done
    arm64_bin="$(swift build -c release --triple "arm64-apple-macosx$minimum_macos" --show-bin-path)/Glint"
    intel_bin="$(swift build -c release --triple "x86_64-apple-macosx$minimum_macos" --show-bin-path)/Glint"
elif [[ $# == 0 ]]; then
    swift build -c release
    native_bin="$(swift build -c release --show-bin-path)/Glint"
else
    printf 'Usage: %s [--distribution]\n' "$0" >&2
    exit 1
fi

stage="$(mktemp -d "$PWD/.build/glint-app.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
bundle="$stage/Glint.app"
iconset="$stage/Glint.iconset"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$iconset"
executable="$bundle/Contents/MacOS/Glint"
if [[ -n "${arm64_bin:-}" ]]; then
    lipo -create "$arm64_bin" "$intel_bin" -output "$executable"
    lipo "$executable" -verify_arch arm64 x86_64
else
    cp "$native_bin" "$executable"
fi
cp Resources/Info.plist "$bundle/Contents/Info.plist"
if [[ -f Resources/AppIcon.png ]]; then
    cp Resources/AppIcon.png "$stage/master.png"
    cp Resources/AppIcon.png "$bundle/Contents/Resources/AppIcon.png"
else
    "$executable" --render-icon "$stage/master.png"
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
if [[ -n "$sign_identity" && "$sign_identity" != "-" ]]; then
    codesign --force --deep --sign "$sign_identity" "$bundle"
    printf 'Signed with persistent identity: %s\n' "$sign_identity"
else
    codesign --force --sign - "$bundle"
    printf 'Signed ad-hoc (run scripts/setup-signing.sh once so macOS remembers Screen Recording permission across rebuilds)\n'
fi
codesign --verify --strict "$bundle"
if [[ -e "$output" ]]; then mv "$output" "$stage/previous"; fi
if ! mv "$bundle" "$output"; then
    if [[ -e "$stage/previous" ]]; then mv "$stage/previous" "$output"; fi
    exit 1
fi
printf 'Built %s\n' "$output"
