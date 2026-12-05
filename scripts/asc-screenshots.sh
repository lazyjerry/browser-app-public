#!/usr/bin/env bash
# 把 dist/screenshots/<語系>/*.png 上傳到 App Store Connect 編輯中版本的 Mac 截圖（APP_DESKTOP），依檔名排序。
# 該語系原有的 Mac 截圖會先刪掉再上傳，所以可重複執行；dist/screenshots/ 沒有的語系不動。
# 用法：scripts/asc-screenshots.sh（先跑 scripts/make-screenshots.sh）
# 環境變數（沒設時從 .env 讀）：ASC_API_KEY、ASC_API_ISSUER
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/lib/asc-api.sh

BUNDLE_ID="${BUNDLE_ID:-cloud.jlab-app.localcove}"
SHOTS="dist/screenshots"
DISPLAY_TYPE="APP_DESKTOP"
[[ -d "$SHOTS" ]] || die "找不到 ${SHOTS}；先跑 scripts/make-screenshots.sh"

APP_ID="$(api GET "/apps?filter%5BbundleId%5D=${BUNDLE_ID}&limit=1" | jq -r '.data[0].id // empty')"
[[ -n "$APP_ID" ]] || die "App Store Connect 沒有 ${BUNDLE_ID} 的 APP 紀錄"
VERSION_ID="$(api GET "/apps/${APP_ID}/appStoreVersions?filter%5Bplatform%5D=MAC_OS&limit=20" \
  | jq -r '[.data[] | select(.attributes.appStoreState | IN("PREPARE_FOR_SUBMISSION","DEVELOPER_REJECTED","REJECTED","METADATA_REJECTED","INVALID_BINARY"))][0].id // empty')"
[[ -n "$VERSION_ID" ]] || die "沒有編輯中的 macOS 版本"
LOCS="$(api GET "/appStoreVersions/${VERSION_ID}/appStoreVersionLocalizations?limit=50")"

# upload_one SET_ID FILE：預約上傳、依 uploadOperations 分段 PUT、送 MD5 確認，印出截圖 id。
upload_one() {
  local set_id="$1" file="$2" size name res shot_id ops n i method url offset length
  size="$(stat -f %z "$file")"
  name="$(basename "$file")"
  res="$(api POST /appScreenshots "$(jq -nc --arg n "$name" --argjson s "$size" --arg set "$set_id" \
    '{data:{type:"appScreenshots",attributes:{fileName:$n,fileSize:$s},relationships:{appScreenshotSet:{data:{type:"appScreenshotSets",id:$set}}}}}')")" || exit 1
  shot_id="$(jq -r .data.id <<< "$res")"
  ops="$(jq -c '.data.attributes.uploadOperations' <<< "$res")"
  n="$(jq length <<< "$ops")"
  for (( i = 0; i < n; i++ )); do
    method="$(jq -r ".[$i].method" <<< "$ops")"
    url="$(jq -r ".[$i].url" <<< "$ops")"
    offset="$(jq -r ".[$i].offset" <<< "$ops")"
    length="$(jq -r ".[$i].length" <<< "$ops")"
    local headers=()
    while IFS= read -r h; do [[ -n "$h" ]] && headers+=(-H "$h"); done < <(jq -r ".[$i].requestHeaders[]? | \"\(.name): \(.value)\"" <<< "$ops")
    tail -c +$((offset + 1)) "$file" | head -c "$length" > "$tmp/part"
    curl -sS --fail -X "$method" ${headers[@]+"${headers[@]}"} --data-binary @"$tmp/part" "$url" >/dev/null || die "上傳 ${name} 第 $((i + 1)) 段失敗"
  done
  api PATCH "/appScreenshots/${shot_id}" "$(jq -nc --arg id "$shot_id" --arg md5 "$(md5 -q "$file")" \
    '{data:{type:"appScreenshots",id:$id,attributes:{uploaded:true,sourceFileChecksum:$md5}}}')" >/dev/null || exit 1
  printf '%s' "$shot_id"
}

all_ids=()
for dir in "$SHOTS"/*/; do
  locale="$(basename "$dir")"
  [[ "$locale" == raw ]] && continue
  files=("$dir"*.png)
  [[ -f "${files[0]}" ]] || continue
  loc_id="$(jq -r --arg l "$locale" '[.data[] | select(.attributes.locale == $l)][0].id // empty' <<< "$LOCS")"
  [[ -n "$loc_id" ]] || { echo "略過 ${locale}：版本沒有這個語系"; continue; }
  echo "==> ${locale}"
  set_id="$(api GET "/appStoreVersionLocalizations/${loc_id}/appScreenshotSets?limit=50" \
    | jq -r --arg t "$DISPLAY_TYPE" '[.data[] | select(.attributes.screenshotDisplayType == $t)][0].id // empty')"
  if [[ -z "$set_id" ]]; then
    set_id="$(api POST /appScreenshotSets "$(jq -nc --arg t "$DISPLAY_TYPE" --arg l "$loc_id" \
      '{data:{type:"appScreenshotSets",attributes:{screenshotDisplayType:$t},relationships:{appStoreVersionLocalization:{data:{type:"appStoreVersionLocalizations",id:$l}}}}}')" | jq -r .data.id)"
  else
    for old in $(api GET "/appScreenshotSets/${set_id}/appScreenshots?limit=50" | jq -r '.data[].id'); do
      api DELETE "/appScreenshots/${old}" >/dev/null
    done
  fi
  for f in "${files[@]}"; do
    id="$(upload_one "$set_id" "$f")"
    all_ids+=("$id")
    echo "    $(basename "$f")"
  done
done
(( ${#all_ids[@]} > 0 )) || die "${SHOTS} 底下沒有截圖"

# 等 Apple 處理完，失敗的列出來。
echo "==> 等待處理"
for (( round = 0; round < 30; round++ )); do
  pending=0; failed=0
  for id in "${all_ids[@]}"; do
    state="$(api GET "/appScreenshots/${id}" | jq -r '.data.attributes.assetDeliveryState.state')"
    case "$state" in
      COMPLETE) ;;
      FAILED) failed=$((failed + 1)); api GET "/appScreenshots/${id}" | jq -r '.data.attributes | "    失敗：\(.fileName) \(.assetDeliveryState.errors)"' ;;
      *) pending=$((pending + 1)) ;;
    esac
  done
  (( pending == 0 )) && break
  sleep 5
done
(( failed == 0 )) || die "${failed} 張截圖處理失敗"
(( pending == 0 )) || die "還有 ${pending} 張在處理中，稍後到 App Store Connect 確認"
echo "==> 完成：${#all_ids[@]} 張截圖已上傳並處理完成"
