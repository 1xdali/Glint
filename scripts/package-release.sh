#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    printf 'Expected a release version in major.minor.patch format, got %s\n' "$version" >&2
    exit 1
fi

GLINT_CODESIGN_IDENTITY="${GLINT_CODESIGN_IDENTITY:--}" ./scripts/build.sh --distribution

release_root="$PWD/.build/releases"
destination="$release_root/v$version"
mkdir -p "$release_root"
stage="$(mktemp -d "$release_root/.glint-release.XXXXXX")"
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/image" "$stage/assets"
ditto .build/distribution/Glint.app "$stage/image/Glint.app"
ln -s /Applications "$stage/image/Applications"

dmg="Glint-$version.dmg"
hdiutil create -volname Glint -srcfolder "$stage/image" -format UDZO "$stage/assets/$dmg"
hdiutil verify "$stage/assets/$dmg"
(
    cd "$stage/assets"
    shasum -a 256 "$dmg" > SHA256SUMS.txt
)
checksum="$(cut -d ' ' -f 1 "$stage/assets/SHA256SUMS.txt")"
cat > "$stage/assets/glint.rb" <<EOF
cask "glint" do
  version "$version"
  sha256 "$checksum"

  url "https://github.com/1xdali/Glint/releases/download/v#{version}/Glint-#{version}.dmg"
  name "Glint"
  desc "Native menu bar screenshot, annotation, OCR, and screen recording tool"
  homepage "https://github.com/1xdali/Glint"

  livecheck do
    url :url
    strategy :github_latest
  end

  depends_on macos: :sonoma

  app "Glint.app"

  uninstall quit: "org.glint.capture"
end
EOF

if [[ -e "$destination" ]]; then mv "$destination" "$stage/previous"; fi
if ! mv "$stage/assets" "$destination"; then
    if [[ -e "$stage/previous" ]]; then mv "$stage/previous" "$destination"; fi
    exit 1
fi
printf 'Release assets: %s\n' "$destination"
