#!/usr/bin/env bash
# 把 dist/macos/Localcove.app 安裝到本機應用程式資料夾。
# 用法：scripts/install-mac.sh [--build]
#   --build  安裝前先跑 scripts/build-mac.sh --universal；不帶時直接用 dist 現有的成品
# 環境變數：INSTALL_DIR（預設 /Applications）
set -euo pipefail

cd "$(dirname "$0")/.."
build=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --build) build=1; shift ;;
    *) echo "未知參數：$1" >&2; exit 1 ;;
  esac
done
INSTALL_DIR="${INSTALL_DIR:-/Applications}"

src="dist/macos/Localcove.app"
if [[ $build -eq 1 ]]; then
  scripts/build-mac.sh --universal
fi
[[ -d "$src" ]] || { echo "找不到 ${src}，先跑 scripts/build-mac.sh 或加 --build" >&2; exit 1; }
codesign --verify --strict "$src"

dest="${INSTALL_DIR}/Localcove.app"
# 執行中的舊版先結束，避免替換到一半的 bundle 還在跑
if pgrep -f "${dest}/Contents/MacOS/Localcove" >/dev/null; then
  osascript -e 'quit app "Localcove"' || true
  sleep 1
fi
rm -rf "$dest"
# 不帶延伸屬性：專案放在 Dropbox 時會沾上 com.dropbox.attrs；bundle 簽章在 _CodeSignature 裡，不受影響
ditto --noextattr "$src" "$dest"
codesign --verify --strict "$dest"
echo "已安裝 ${dest}（$(lipo -archs "${dest}/Contents/MacOS/Localcove")）"
