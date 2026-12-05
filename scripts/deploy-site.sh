#!/usr/bin/env bash
# 把 site/（行銷首頁、隱私權政策、支援頁）部署到 Cloudflare Pages 專案 localcove，
# 正式網址 https://localcove.jlab-app.cloud/。需要先登入 wrangler（wrangler login）。
# 登入的帳號不只一個時，用 CLOUDFLARE_ACCOUNT_ID 指定 localcove 專案所在的帳號。
set -euo pipefail
cd "$(dirname "$0")/.."

PROJECT="${PAGES_PROJECT:-localcove}"
SITE_URL="${SITE_URL:-https://localcove.jlab-app.cloud}"

if command -v wrangler >/dev/null 2>&1; then
  WRANGLER=(wrangler)
else
  WRANGLER=(npx --yes wrangler)
fi

"${WRANGLER[@]}" pages deploy site --project-name "$PROJECT" --branch main --commit-dirty=true

echo "==> 檢查正式網址（CDN 更新可能要幾秒）"
fail=0
for path in / /download/ /privacy/ /support/; do
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 10 "$SITE_URL$path" || true)"
  echo "  $path → $code"
  [[ "$code" == "200" ]] || fail=1
done
for path in /privacy /privacy-policy; do
  loc="$(curl -sI --max-time 10 "$SITE_URL$path" | awk 'tolower($1)=="location:"{print $2}' | tr -d '\r' || true)"
  echo "  $path → ${loc:-（沒有轉址）}"
  [[ "$loc" == */privacy/ ]] || fail=1
done
exit "$fail"
