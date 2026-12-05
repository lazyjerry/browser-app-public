#!/usr/bin/env bash
# 交付前檢查：gofmt、go vet（macOS 與 Windows 兩個平台）、單元測試。
set -euo pipefail

cd "$(dirname "$0")/.."
unformatted="$(gofmt -l .)"
if [[ -n "$unformatted" ]]; then
  echo "以下檔案沒有 gofmt：" >&2
  echo "$unformatted" >&2
  exit 1
fi
go vet ./...
GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go vet ./...
go test ./...
echo "檢查通過"
