#!/usr/bin/env bash
# 打包 macOS 的 Localcove.app 到 dist/macos/。
# 用法：scripts/build-mac.sh [--universal] [--sign "Developer ID Application: 名稱 (TEAMID)"]
#   --universal  同時編 arm64 與 amd64，用 lipo 合成 universal binary
#   --sign       用指定憑證簽章並開啟 hardened runtime；不帶時做 ad-hoc 簽章（只能在本機跑）
# 環境變數：BUNDLE_ID（預設 cloud.jlab-app.localcove）、VERSION（預設 0.1.0）、BUILD_NUMBER（CFBundleVersion，預設同 VERSION；上傳 App Store 每次都要遞增）、
#   COPYRIGHT（「關於」視窗的版權字串，沒設時讀 .env 的 ASC_COPYRIGHT）
# 最低 macOS 版本固定 13.0（Go 1.27 的下限）；執行檔的 minos 與 Info.plist 的 LSMinimumSystemVersion 都由 MIN_MACOS 決定。
set -euo pipefail

cd "$(dirname "$0")/.."
universal=0
identity="-"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --universal) universal=1; shift ;;
    --sign) identity="$2"; shift 2 ;;
    *) echo "未知參數：$1" >&2; exit 1 ;;
  esac
done
BUNDLE_ID="${BUNDLE_ID:-cloud.jlab-app.localcove}"
VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-$VERSION}"
MIN_MACOS="13.0"
# 沒指定時 clang 以建置機的系統版本當 minos，舊版 macOS 會打不開。
# 用 CGO_CFLAGS／CGO_LDFLAGS 而不是 MACOSX_DEPLOYMENT_TARGET：後者不在 Go 建置快取的鍵裡，會連結到舊目標編出來的 cgo 物件。
export CGO_CFLAGS="-O2 -g -mmacosx-version-min=${MIN_MACOS}"
export CGO_LDFLAGS="-mmacosx-version-min=${MIN_MACOS}"

scripts/fetch-three.sh

app="dist/macos/Localcove.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
bin="$app/Contents/MacOS/Localcove"

build() { CGO_ENABLED=1 GOOS=darwin GOARCH="$1" go build -trimpath -ldflags "-s -w" -o "$2" .; }

if [[ $universal -eq 1 ]]; then
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT
  build arm64 "$tmp/arm64"
  build amd64 "$tmp/amd64"
  lipo -create -output "$bin" "$tmp/arm64" "$tmp/amd64"
else
  build "$(go env GOARCH)" "$bin"
fi
[[ -x "$bin" ]] || { echo "編譯失敗" >&2; exit 1; }

sed -e "s/__BUNDLE_ID__/${BUNDLE_ID}/g" -e "s/__VERSION__/${VERSION}/g" -e "s/__MIN_MACOS__/${MIN_MACOS}/g" -e "s/__BUILD__/${BUILD_NUMBER}/g" packaging/Info.plist > "$app/Contents/Info.plist"
# 「關於」視窗的版權字串。含個人姓名不進版控：取 COPYRIGHT，沒設時讀 .env 的 ASC_COPYRIGHT（與上架資料共用），都沒有就不加。
COPYRIGHT="${COPYRIGHT:-$( { [[ -f .env ]] && sed -n -E 's/^ASC_COPYRIGHT=//p' .env | tail -n 1 | tr -d "\"'"; } || true )}"
if [[ -n "$COPYRIGHT" ]]; then
  plutil -insert NSHumanReadableCopyright -string "$COPYRIGHT" "$app/Contents/Info.plist"
fi
plutil -lint "$app/Contents/Info.plist" >/dev/null
cp packaging/icon/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp packaging/PrivacyInfo.xcprivacy "$app/Contents/Resources/PrivacyInfo.xcprivacy"

# Developer ID 與 Mac App Store 用同一份 entitlements（含沙盒）；ad-hoc 也套用，本機測試才跟正式版一致。
if [[ "$identity" == "-" ]]; then
  codesign --force --options runtime --entitlements packaging/entitlements.plist --sign - "$app"
else
  codesign --force --timestamp --options runtime --entitlements packaging/entitlements.plist --sign "$identity" "$app"
fi
codesign --verify --strict "$app"
echo "已輸出 ${app}（$(lipo -archs "${bin}")，簽章：${identity}）"
