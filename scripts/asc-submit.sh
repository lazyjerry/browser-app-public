#!/usr/bin/env bash
# 把 App Store Connect 編輯中的 macOS 版本送審。送出前檢查建置、截圖、年齡分級、審查聯絡人，缺一就停。
# 用法：scripts/asc-submit.sh [--build 建置號碼] [--check] [--yes] | --withdraw [--yes]
#   --build     先等該建置（CFBundleVersion）處理完成，再掛到版本上取代原本的建置
#   --check     只做送審前檢查，不送出
#   --yes       不再詢問確認（送審會通知 Apple 開始審查，送出後只能撤回）
#   --withdraw  撤回等待審查或審查中的提交，等版本回到可編輯狀態後結束（審查排隊會重來）
# 環境變數（沒設時從 .env 讀）：ASC_API_KEY、ASC_API_ISSUER
# App Privacy 問卷 API 查不到，沒填的話 Apple 會在送出這一步回錯誤，腳本照實印出。
# 被拒後重送：沿用狀態為 UNRESOLVED_ISSUES 的那筆提交再送出，不另建新的。
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/lib/asc-api.sh

check_only=0; yes=0; want_build=""; withdraw=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --withdraw) withdraw=1; shift ;;
    --check) check_only=1; shift ;;
    --yes) yes=1; shift ;;
    --build) want_build="$2"; shift 2 ;;
    *) die "未知參數：$1" ;;
  esac
done
BUNDLE_ID="${BUNDLE_ID:-cloud.jlab-app.localcove}"
problems=0
ok() { printf '  ✓ %s\n' "$1"; }
bad() { printf '  ✗ %s\n' "$1"; problems=$((problems + 1)); }

APP_ID="$(api GET "/apps?filter%5BbundleId%5D=${BUNDLE_ID}&limit=1" | jq -r '.data[0].id // empty')"
[[ -n "$APP_ID" ]] || die "App Store Connect 沒有 ${BUNDLE_ID} 的 APP 紀錄"

if [[ $withdraw -eq 1 ]]; then
  sub="$(api GET "/reviewSubmissions?filter%5Bapp%5D=${APP_ID}&filter%5Bplatform%5D=MAC_OS&filter%5Bstate%5D=WAITING_FOR_REVIEW,IN_REVIEW&include=items&limit=1" | jq -c '.data[0] // empty')"
  [[ -n "$sub" ]] || die "沒有等待審查或審查中的 macOS 提交"
  sub_id="$(jq -r .id <<< "$sub")"
  echo "==> 撤回提交 ${sub_id}（狀態 $(jq -r .attributes.state <<< "$sub")）"
  if [[ $yes -eq 0 ]]; then
    printf '撤回後審查排隊要重來，確定？ [y/N] '
    read -r answer
    [[ "$answer" == [yY]* ]] || { echo "已取消"; exit 1; }
  fi
  api PATCH "/reviewSubmissions/${sub_id}" "$(jq -nc --arg id "$sub_id" '{data:{type:"reviewSubmissions",id:$id,attributes:{canceled:true}}}')" >/dev/null
  # 撤回是非同步的：提交先變 CANCELING，版本回到 DEVELOPER_REJECTED 才能改版本號、換建置。
  for (( i = 0; i < 40; i++ )); do
    state="$(api GET "/apps/${APP_ID}/appStoreVersions?filter%5Bplatform%5D=MAC_OS&filter%5BappStoreState%5D=WAITING_FOR_REVIEW,IN_REVIEW&limit=1" | jq -r '.data | length')"
    [[ "$state" == "0" ]] && { echo "    已撤回，版本回到可編輯狀態"; exit 0; }
    sleep 15
  done
  die "等了 10 分鐘版本還在審查狀態，到 App Store Connect 確認"
fi
version="$(api GET "/apps/${APP_ID}/appStoreVersions?filter%5Bplatform%5D=MAC_OS&limit=20" \
  | jq -c '[.data[] | select(.attributes.appStoreState | IN("PREPARE_FOR_SUBMISSION","DEVELOPER_REJECTED","REJECTED","METADATA_REJECTED","INVALID_BINARY","READY_FOR_REVIEW"))][0] // empty')"
[[ -n "$version" ]] || die "沒有可送審的 macOS 版本"
VERSION_ID="$(jq -r .id <<< "$version")"
if [[ -n "$want_build" ]]; then
  echo "==> 等建置 ${want_build} 處理完成"
  build_id=""
  for (( i = 0; i < 120; i++ )); do
    b="$(api GET "/builds?filter%5Bapp%5D=${APP_ID}&filter%5Bversion%5D=${want_build}&filter%5BpreReleaseVersion.version%5D=$(jq -r .attributes.versionString <<< "$version")&limit=1" | jq -c '.data[0] // empty')"
    state="未出現"; [[ -n "$b" ]] && state="$(jq -r .attributes.processingState <<< "$b")"
    [[ "$state" == "VALID" ]] && { build_id="$(jq -r .id <<< "$b")"; break; }
    [[ "$state" == "FAILED" || "$state" == "INVALID" ]] && die "建置 ${want_build} 處理失敗（${state}）"
    (( i % 6 == 0 )) && echo "    ${state}"
    sleep 30
  done
  [[ -n "$build_id" ]] || die "等了 60 分鐘建置 ${want_build} 還沒處理完"
  api PATCH "/appStoreVersions/${VERSION_ID}/relationships/build" "$(jq -nc --arg b "$build_id" '{data:{type:"builds",id:$b}}')" >/dev/null
  echo "    已掛上建置 ${want_build}"
fi

echo "==> 送審前檢查：版本 $(jq -r .attributes.versionString <<< "$version")"

build="$(api GET "/appStoreVersions/${VERSION_ID}/build" | jq -c '.data // empty')"
if [[ -n "$build" ]]; then
  state="$(jq -r .attributes.processingState <<< "$build")"
  [[ "$state" == "VALID" ]] && ok "建置 $(jq -r .attributes.version <<< "$build") 已掛上" || bad "建置狀態是 ${state}"
else
  bad "版本還沒掛建置"
fi

locs="$(api GET "/appStoreVersions/${VERSION_ID}/appStoreVersionLocalizations?limit=50")"
for loc_id in $(jq -r '.data[].id' <<< "$locs"); do
  locale="$(jq -r --arg id "$loc_id" '.data[] | select(.id == $id) | .attributes.locale' <<< "$locs")"
  attrs="$(jq -c --arg id "$loc_id" '.data[] | select(.id == $id) | .attributes' <<< "$locs")"
  [[ -n "$(jq -r '.description // empty' <<< "$attrs")" && -n "$(jq -r '.supportUrl // empty' <<< "$attrs")" ]] \
    && ok "${locale} 描述與支援網址" || bad "${locale} 缺描述或支援網址"
  count="$(api GET "/appStoreVersionLocalizations/${loc_id}/appScreenshotSets?include=appScreenshots&limit=50" \
    | jq '[.data[] | select(.attributes.screenshotDisplayType == "APP_DESKTOP") | .relationships.appScreenshots.data[]?] | length')"
  (( count > 0 )) && ok "${locale} Mac 截圖 ${count} 張" || bad "${locale} 沒有 Mac 截圖"
done

info_rating="$(api GET "/apps/${APP_ID}/appInfos" | jq -r '[.data[] | select(.attributes.state != "READY_FOR_DISTRIBUTION")][0].attributes.appStoreAgeRating // empty')"
[[ -n "$info_rating" ]] && ok "年齡分級 ${info_rating}" || bad "年齡分級問卷還沒填"

review="$(api GET "/appStoreVersions/${VERSION_ID}/appStoreReviewDetail" | jq -c '.data.attributes? // empty')"
if [[ -n "$review" && -n "$(jq -r '.contactPhone // empty' <<< "$review")" ]]; then
  ok "審查聯絡人與電話"
else
  bad "審查資訊缺聯絡電話（.env 設 ASC_REVIEW_PHONE 後跑 scripts/asc-metadata.sh）"
fi
echo "  · App Privacy 問卷 API 查不到，請確認已在網頁發布（Data Not Collected）"

(( problems == 0 )) || die "${problems} 項未完成，先補齊再送審"
[[ $check_only -eq 1 ]] && { echo "==> 檢查通過（--check，未送出）"; exit 0; }

if [[ $yes -eq 0 ]]; then
  printf '送出審查？送出後只能在網頁撤回 [y/N] '
  read -r answer
  [[ "$answer" == [yY]* ]] || { echo "已取消"; exit 1; }
fi

echo "==> 送審"
sub_id="$(api GET "/reviewSubmissions?filter%5Bapp%5D=${APP_ID}&filter%5Bplatform%5D=MAC_OS&filter%5Bstate%5D=READY_FOR_REVIEW,UNRESOLVED_ISSUES&limit=1" | jq -r '.data[0].id // empty')"
if [[ -z "$sub_id" ]]; then
  sub_id="$(api POST /reviewSubmissions "$(jq -nc --arg app "$APP_ID" \
    '{data:{type:"reviewSubmissions",attributes:{platform:"MAC_OS"},relationships:{app:{data:{type:"apps",id:$app}}}}}')" | jq -r .data.id)"
fi
has_item="$(api GET "/reviewSubmissions/${sub_id}/items?include=appStoreVersion" \
  | jq -r --arg v "$VERSION_ID" '[.data[] | select(.relationships.appStoreVersion.data.id? == $v)] | length')"
if [[ "$has_item" == "0" ]]; then
  api POST /reviewSubmissionItems "$(jq -nc --arg s "$sub_id" --arg v "$VERSION_ID" \
    '{data:{type:"reviewSubmissionItems",relationships:{reviewSubmission:{data:{type:"reviewSubmissions",id:$s}},appStoreVersion:{data:{type:"appStoreVersions",id:$v}}}}}')" >/dev/null
fi
# 被拒的項目要先標成 resolved，否則送出會回 409（Version is not ready to be submitted yet）。
for item_id in $(api GET "/reviewSubmissions/${sub_id}/items" | jq -r '.data[] | select(.attributes.state == "REJECTED") | .id'); do
  api PATCH "/reviewSubmissionItems/${item_id}" "$(jq -nc --arg id "$item_id" '{data:{type:"reviewSubmissionItems",id:$id,attributes:{resolved:true}}}')" >/dev/null
  echo "    已將被拒的項目標成 resolved"
done
api PATCH "/reviewSubmissions/${sub_id}" "$(jq -nc --arg id "$sub_id" '{data:{type:"reviewSubmissions",id:$id,attributes:{submitted:true}}}')" \
  | jq -r '"==> 已送審，狀態 \(.data.attributes.state)"'
