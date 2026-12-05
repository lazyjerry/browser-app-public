#!/usr/bin/env bash
# 下載離線時鐘用的 three.js 到 web/vendor/，已存在且雜湊相符就跳過。
# 版本鎖在 0.170.0：r171 起 three.module.min.js 會再 import three.core.min.js，單檔內嵌會壞掉（見 docs/adr/0004）。
set -euo pipefail

cd "$(dirname "$0")/.."
VERSION="0.170.0"
SHA256="08fd7545d13d2c7fb65ab691530a802dafefd638596501854f267d0fb13c39e7"
DEST="web/vendor/three.module.min.js"
URL="https://cdn.jsdelivr.net/npm/three@${VERSION}/build/three.module.min.js"

sum() { shasum -a 256 "$1" | awk '{print $1}'; }

if [[ -f "$DEST" && "$(sum "$DEST")" == "$SHA256" ]]; then
  echo "three.js ${VERSION} 已就緒：$DEST"
  exit 0
fi

mkdir -p "$(dirname "$DEST")"
tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
curl -fsSL "$URL" -o "$tmp"
if [[ "$(sum "$tmp")" != "$SHA256" ]]; then
  echo "雜湊不符，拒絕寫入：$URL" >&2
  exit 1
fi
mv "$tmp" "$DEST"
trap - EXIT
echo "已下載 three.js ${VERSION}：$DEST"
