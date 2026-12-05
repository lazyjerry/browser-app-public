#!/usr/bin/env bash
# 產生 APP 圖示：packaging/icon/AppIcon.icns（macOS）、packaging/icon/AppIcon-1024.png（上架用），
# 以及根目錄的 rsrc_windows_<arch>.syso（Windows 圖示資源，go build 會自動連進 exe）。
# 主圖來源是 packaging/icon/source.png；可把新的 master PNG 當第一個參數傳入。
# scripts/makeicon/main.go 會裁掉生成圖外圍雜訊並輸出各尺寸；產物一併保存，建置時不必重產。
# 需要 macOS（iconutil）；第一次執行時 go run 會下載 go-winres。
set -euo pipefail

if [[ $# -gt 1 ]]; then
  echo "用法：scripts/make-icons.sh [master.png]" >&2
  exit 2
fi
source_arg=""
if [[ $# -eq 1 ]]; then
  source_arg="$(cd "$(dirname "$1")" && pwd)/$(basename "$1")"
fi

cd "$(dirname "$0")/.."
WINRES="github.com/tc-hib/go-winres@v0.3.3"
out="packaging/icon"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

source_png="$out/source.png"
install_source=0
if [[ -n "$source_arg" && "$source_arg" != "$(pwd)/$out/source.png" ]]; then
  source_png="$source_arg"
	install_source=1
fi

go run ./scripts/makeicon "$source_png" "$tmp/png" 16 24 32 48 64 128 256 512 1024

# macOS：iconutil 只認 iconset 內固定的檔名。
iconset="$tmp/AppIcon.iconset"
mkdir -p "$iconset" "$out"
for s in 16 32 128 256 512; do
  cp "$tmp/png/icon_${s}.png" "$iconset/icon_${s}x${s}.png"
  cp "$tmp/png/icon_$((s * 2)).png" "$iconset/icon_${s}x${s}@2x.png"
done
iconutil -c icns -o "$out/AppIcon.icns" "$iconset"
cp "$tmp/png/icon_1024.png" "$out/AppIcon-1024.png"

# Windows：圖示資源 ID 固定為 1，platform_windows.go 的 IconId 靠它載入視窗圖示。
cat > "$tmp/png/winres.json" <<'JSON'
{
  "RT_GROUP_ICON": {
    "#1": {
      "0000": ["icon_256.png", "icon_64.png", "icon_48.png", "icon_32.png", "icon_24.png", "icon_16.png"]
    }
  }
}
JSON
go run "$WINRES" make --in "$tmp/png/winres.json" --arch amd64,arm64 --out rsrc
if [[ "$install_source" -eq 1 ]]; then
  cp "$source_arg" "$out/source.png"
fi
echo "已輸出 $out/AppIcon.icns、$out/AppIcon-1024.png、rsrc_windows_amd64.syso、rsrc_windows_arm64.syso"
