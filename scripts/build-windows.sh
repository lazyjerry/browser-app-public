#!/usr/bin/env bash
# 交叉編譯 Windows 版（不需要 cgo），輸出到 dist/windows-<arch>/Localcove.exe。
# 用法：scripts/build-windows.sh [amd64|arm64 ...]，不帶參數時兩種都編。
set -euo pipefail

cd "$(dirname "$0")/.."
scripts/fetch-three.sh
archs=("$@")
[[ ${#archs[@]} -eq 0 ]] && archs=(amd64 arm64)

for arch in "${archs[@]}"; do
  out="dist/windows-${arch}/Localcove.exe"
  mkdir -p "$(dirname "$out")"
  # -H windowsgui：不跳出主控台視窗。
  GOOS=windows GOARCH="$arch" CGO_ENABLED=0 go build -trimpath -ldflags "-s -w -H windowsgui" -o "$out" .
  echo "已輸出 $out"
done
echo "使用者電腦需要 Microsoft Edge WebView2 Runtime（Windows 11 內建；Windows 10 多半已隨 Edge 安裝）。"
