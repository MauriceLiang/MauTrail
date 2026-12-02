#!/usr/bin/env bash
# Build a normal drag-to-Applications disk image, then verify its mounted contents.
set -euo pipefail
cd "$(dirname "$0")/.."
output="${1:?usage: package-macos.sh output.dmg}"
mkdir -p "$(dirname "$output")"
tmp="$(mktemp -d)"
stage="$tmp/stage"
mount="$tmp/mount"
mkdir -p "$stage" "$mount"
mounted=0
cleanup() {
  if [ "$mounted" = 1 ]; then hdiutil detach "$mount" -force >/dev/null || return 1; fi
  rm -rf "$tmp"
}
trap cleanup EXIT
ditto dist/MauTrail.app "$stage/MauTrail.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname MauTrail -fs HFS+ -srcfolder "$stage" -ov -format UDZO "$output"
hdiutil verify "$output"
hdiutil attach "$output" -readonly -nobrowse -mountpoint "$mount"
mounted=1
test -d "$mount/MauTrail.app"
test -L "$mount/Applications"
test "$(readlink "$mount/Applications")" = "/Applications"
test -d "$mount/Applications"
test -f "$mount/MauTrail.app/Contents/Resources/zh-Hans.lproj/InfoPlist.strings"
codesign --verify --deep --strict "$mount/MauTrail.app"
echo "Verified: MauTrail.app and Applications -> /Applications"
hdiutil detach "$mount"
mounted=0
