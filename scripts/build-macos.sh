#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
arch="${1:-$(uname -m)}"
case "$arch" in
  arm64|aarch64) arch=arm64; target=aarch64-apple-darwin ;;
  x86_64) target=x86_64-apple-darwin ;;
  *) echo "Unsupported architecture: $arch" >&2; exit 1 ;;
esac
export MACOSX_DEPLOYMENT_TARGET=13.0
rustup target add "$target"
cargo build --release --target "$target"
app="dist/MauTrail.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
clang -arch "$arch" -fobjc-arc -fblocks -O2 -mmacosx-version-min=13.0 -Iinclude platform/macos/main.m \
  "target/$target/release/libmautrail_core.a" -framework AppKit -framework QuartzCore -framework CoreGraphics \
  -framework Foundation -framework Security -framework SystemConfiguration -liconv -lresolv -o "$app/Contents/MacOS/MauTrail"
cp platform/macos/Info.plist "$app/Contents/Info.plist"
python3 scripts/prepare-icons.py platform/macos/MauTrail.icns dist/icons
cp dist/icons/MauTrail.icns "$app/Contents/Resources/MauTrail.icns"
cp LICENSE "$app/Contents/Resources/LICENSE"
for locale in en zh-Hans; do
  mkdir -p "$app/Contents/Resources/$locale.lproj"
  cp "platform/macos/$locale.lproj/InfoPlist.strings" "$app/Contents/Resources/$locale.lproj/"
  plutil -lint "$app/Contents/Resources/$locale.lproj/InfoPlist.strings"
done
codesign --force --sign - "$app"
