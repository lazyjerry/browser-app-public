#!/usr/bin/env bash
# 在本機靜態伺服器上驗證 Cloudflare Pages 網站的寬、窄版面與核心路由。
set -euo pipefail

cd "$(dirname "$0")/.."

[[ "$(sips -g pixelWidth site/jerry.png 2>/dev/null | awk '/pixelWidth/{print $2}')" == "128" ]]
[[ "$(sips -g pixelHeight site/jerry.png 2>/dev/null | awk '/pixelHeight/{print $2}')" == "128" ]]
[[ "$(sips -g pixelWidth site/assets/icon.png 2>/dev/null | awk '/pixelWidth/{print $2}')" == "256" ]]
[[ "$(sips -g pixelHeight site/assets/icon.png 2>/dev/null | awk '/pixelHeight/{print $2}')" == "256" ]]
[[ "$(sips -g pixelWidth site/assets/localcove-share.png 2>/dev/null | awk '/pixelWidth/{print $2}')" == "1080" ]]
[[ "$(sips -g pixelHeight site/assets/localcove-share.png 2>/dev/null | awk '/pixelHeight/{print $2}')" == "1350" ]]
for page in site/index.html site/download/index.html site/privacy/index.html site/support/index.html site/404.html; do
  [[ "$(grep -F -c '<img src="/jerry.png" width="1" height="1" alt="" aria-hidden="true">' "$page")" == "1" ]]
  [[ "$(grep -F -c '<link rel="stylesheet" href="/assets/style-20261205-2.css">' "$page")" == "1" ]]
  [[ "$(grep -F -c '<script src="/assets/site-20261104.js" defer></script>' "$page")" == "1" ]]
done
if rg -n '<script(?! src="/assets/site-20261104\.js" defer></script>)' site --glob '*.html' --pcre2; then
  echo "site/ 只能載入共用網站腳本。" >&2
  exit 1
fi
[[ ! -e site/assets/style.css ]]
[[ ! -e site/assets/language-tabs.js ]]
[[ ! -e site/assets/style-20261104.css ]]
[[ ! -e site/assets/style-20261104-2.css ]]
[[ ! -e site/assets/style-20261205.css ]]
[[ ! -e site/assets/language-tabs-20261104.js ]]
node --check site/assets/site-20261104.js

server_pid=""
cleanup() {
  if [[ -n "$server_pid" ]]; then
    kill "$server_pid" 2>/dev/null || true
    wait "$server_pid" 2>/dev/null || true
  fi
}
trap cleanup EXIT

python3 -m http.server 4173 --bind 127.0.0.1 --directory site >/tmp/localcove-site-server.log 2>&1 &
server_pid="$!"
for _ in {1..50}; do
  curl -fsS --max-time 1 http://127.0.0.1:4173/ >/dev/null 2>&1 && break
  sleep .1
done
curl -fsS --max-time 2 http://127.0.0.1:4173/ >/dev/null
python3 scripts/test-site.py
