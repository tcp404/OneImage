#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/ImageShift.app"
if [[ "$(uname -m)" != "arm64" ]]; then
    print -u2 "当前内置 WebP 静态库为 Apple Silicon arm64；Intel 版本需替换为对应架构库。"
    exit 1
fi
swift build --disable-sandbox --package-path "$ROOT" -c release
BIN="$(swift build --disable-sandbox --package-path "$ROOT" -c release --show-bin-path)"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$ROOT/.build/AppIcon.iconset"
cp "$BIN/ImageShift" "$APP/Contents/MacOS/ImageShift"
cp "$ROOT/scripts/Info.plist" "$APP/Contents/Info.plist"
if [[ -n "${VERSION:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi
if [[ -n "${BUILD_NUMBER:-}" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP/Contents/Info.plist"
fi
cp "$ROOT/Vendor/WebP/LICENSE" "$APP/Contents/Resources/WebP-LICENSE.txt"
cp "$ROOT/Vendor/WebP/PATENTS" "$APP/Contents/Resources/WebP-PATENTS.txt"
swift "$ROOT/scripts/MakeIcon.swift" "$ROOT/.build/AppIcon.iconset"
iconutil -c icns "$ROOT/.build/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
chmod +x "$APP/Contents/MacOS/ImageShift"
# Explicit opt-in only: never pick a certificate automatically from the keychain.
IDENTITY="${CODESIGN_IDENTITY:--}"
if [[ "$IDENTITY" == "-" ]]; then
    codesign --force --sign - "$APP"
else
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
fi
codesign --verify --strict "$APP"
print "构建完成：$APP"
