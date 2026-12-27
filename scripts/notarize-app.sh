#!/bin/zsh
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/dist/ImageShift.app"
ARCHIVE="$ROOT/dist/ImageShift-macOS-arm64.zip"
: "${NOTARY_PROFILE:?请提供已获授权的钥匙串公证凭据配置名 NOTARY_PROFILE。}"
[[ -d "$APP" ]] || { print -u2 "请先用已授权的 Developer ID Application 证书构建应用。"; exit 1; }
SIGNATURE="$(codesign -dv --verbose=4 "$APP" 2>&1)"
[[ "$SIGNATURE" == *"Authority=Developer ID Application:"* && "$SIGNATURE" == *"runtime"* ]] || {
    print -u2 "应用必须使用 Developer ID Application 证书和 Hardened Runtime 签名；不会自动选取证书。"
    exit 1
}
codesign --verify --strict "$APP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ARCHIVE"
xcrun notarytool submit "$ARCHIVE" --keychain-profile "$NOTARY_PROFILE" --wait --output-format json > "$ROOT/dist/notarization-result.json"
STATUS="$(plutil -extract status raw -o - "$ROOT/dist/notarization-result.json")"
[[ "$STATUS" == "Accepted" ]] || { print -u2 "公证未获接受，未装订。详情：$ROOT/dist/notarization-result.json"; exit 1; }
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$ARCHIVE"
print "公证及装订完成：$ARCHIVE"
