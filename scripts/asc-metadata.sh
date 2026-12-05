#!/usr/bin/env bash
# 把 packaging/appstore/ 的上架資料寫到 App Store Connect，可重複執行（內容相同等於沒變）：
#   APP 資訊各語系的名稱、副標題、隱私權政策網址；年齡分級問卷；第三方內容聲明
#   編輯中版本的版權、各語系的描述、關鍵字、宣傳文字、新功能、支援網址、行銷網址；審查聯絡人與備註
#   價格（免費）與上架地區（全部）：只在還沒設定時建立，已設定的不覆寫
# 用法：scripts/asc-metadata.sh [--show] [--version 版本]
#   --show     只印出 App Store Connect 目前的內容，不寫入
#   --version  沒有編輯中的 macOS 版本時建立這個版本（例如 1.1.0）；已有編輯中版本時必須跟它一致
# 環境變數（沒設時從 .env 讀）：ASC_API_KEY、ASC_API_ISSUER，以及選填的
#   ASC_COPYRIGHT、ASC_REVIEW_FIRST_NAME、ASC_REVIEW_LAST_NAME、ASC_REVIEW_PHONE（個人資料不放進版控）
# API 不支援、要在網頁做的：App Privacy 問卷、截圖、APP 名稱以外的類別調整。
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/lib/asc-api.sh

BUNDLE_ID="${BUNDLE_ID:-cloud.jlab-app.localcove}"
DIR="packaging/appstore"
SETTINGS="$DIR/settings.json"
show=0; want_version=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --show) show=1; shift ;;
    --version) [[ -n "${2:-}" ]] || die "--version 要接版本號"; want_version="$2"; shift 2 ;;
    *) die "未知參數：$1" ;;
  esac
done
[[ -f "$SETTINGS" ]] || die "找不到 $SETTINGS"
setting() { jq -r "$1 // empty" "$SETTINGS"; }
for k in COPYRIGHT REVIEW_FIRST_NAME REVIEW_LAST_NAME REVIEW_PHONE; do
  eval "ASC_$k=\"\${ASC_$k:-\$(env_value ASC_$k)}\""
done

# text LOCALE FIELD：讀 <語系>/<欄位>.txt，去掉結尾換行；檔案不存在印空字串。
text() { [[ -f "$DIR/$1/$2.txt" ]] && jq -Rs 'rtrimstr("\n")' "$DIR/$1/$2.txt" || echo 'null'; }
# 檢查字數上限（以字元計），超過就停，免得送到一半才被 API 擋下。
check_len() {
  local f="$DIR/$1/$2.txt" max="$3" n
  [[ -f "$f" ]] || return 0
  n="$(jq -Rs 'rtrimstr("\n") | length' "$f")"
  (( n <= max )) || die "$f 有 $n 字，上限 $max"
}
LOCALES="$(jq -r '.locales[]' "$SETTINGS")"
for l in $LOCALES; do
  check_len "$l" name 30; check_len "$l" subtitle 30; check_len "$l" keywords 100
  check_len "$l" promotional_text 170; check_len "$l" description 4000; check_len "$l" whats_new 4000
done

# ── 找 APP、可編輯的 APP 資訊與版本 ───────────────────────────────────
APP_ID="$(api GET "/apps?filter%5BbundleId%5D=${BUNDLE_ID}&limit=1" | jq -r '.data[0].id // empty')"
[[ -n "$APP_ID" ]] || die "App Store Connect 沒有 ${BUNDLE_ID} 的 APP 紀錄；先跑 scripts/setup-mas.sh"
EDITABLE='["PREPARE_FOR_SUBMISSION","DEVELOPER_REJECTED","REJECTED","METADATA_REJECTED","INVALID_BINARY","WAITING_FOR_REVIEW"]'
# 版本要先找（或建立）再找 APP 資訊：已上架的 APP 要等新版本建立後，才會出現可編輯的 APP 資訊。
editing="$(api GET "/apps/${APP_ID}/appStoreVersions?filter%5Bplatform%5D=MAC_OS&limit=20" \
  | jq -c --argjson ok "$EDITABLE" '[.data[] | select(.attributes.appStoreState as $s | $ok | index($s))][0] // empty')"
if [[ -n "$editing" ]]; then
  VERSION_ID="$(jq -r .id <<< "$editing")"
  current="$(jq -r .attributes.versionString <<< "$editing")"
  state="$(jq -r .attributes.appStoreState <<< "$editing")"
  if [[ -n "$want_version" && "$want_version" != "$current" ]]; then
    [[ "$state" != "WAITING_FOR_REVIEW" && $show -eq 0 ]] \
      || die "編輯中的版本是 ${current}（${state}），跟 --version ${want_version} 不一致；審查中的先用 scripts/asc-submit.sh --withdraw 撤回"
    echo "==> 版本號 ${current} 改成 ${want_version}（${state}）"
    api PATCH "/appStoreVersions/${VERSION_ID}" "$(jq -nc --arg id "$VERSION_ID" --arg v "$want_version" \
      '{data:{type:"appStoreVersions",id:$id,attributes:{versionString:$v}}}')" >/dev/null
  fi
elif [[ -n "$want_version" && $show -eq 0 ]]; then
  echo "==> 建立 macOS 版本 ${want_version}"
  VERSION_ID="$(api POST /appStoreVersions "$(jq -nc --arg v "$want_version" --arg app "$APP_ID" \
    '{data:{type:"appStoreVersions",attributes:{platform:"MAC_OS",versionString:$v},relationships:{app:{data:{type:"apps",id:$app}}}}}')" \
    | jq -r .data.id)" || exit 1
  echo "    已建立"
else
  die "沒有編輯中的 macOS 版本；加 --version <版本> 建立"
fi
INFO_ID="$(api GET "/apps/${APP_ID}/appInfos" \
  | jq -r --argjson ok "$EDITABLE" '[.data[] | select(.attributes.state as $s | $ok | index($s))][0].id // empty')"
[[ -n "$INFO_ID" ]] || die "沒有可編輯的 APP 資訊（目前版本可能已上架或審查中）"

# has_price：價格排程已有手動價格。還沒建立過排程時 API 回 404，當成未設定。
has_price() {
  local n
  n="$(api GET "/apps/${APP_ID}/appPriceSchedule?include=manualPrices" 2>/dev/null | jq '[.included[]?] | length' 2>/dev/null || echo 0)"
  [[ "${n:-0}" -gt 0 ]]
}

if [[ $show -eq 1 ]]; then
  echo "== APP"; api GET "/apps/${APP_ID}" | jq -c '.data.attributes | {name, primaryLocale, contentRightsDeclaration}'
  echo "== 版本"; api GET "/appStoreVersions/${VERSION_ID}" | jq -c '.data.attributes | {versionString, appStoreState, copyright}'
  echo "== APP 資訊語系"; api GET "/appInfos/${INFO_ID}/appInfoLocalizations" | jq -c '.data[].attributes | {locale, name, subtitle, privacyPolicyUrl}'
  echo "== 版本語系"; api GET "/appStoreVersions/${VERSION_ID}/appStoreVersionLocalizations" \
    | jq -c '.data[].attributes | {locale, supportUrl, marketingUrl, keywords, promotionalText, description: (.description // "" | .[0:40]), whatsNew}'
  echo "== 年齡分級"; api GET "/appInfos/${INFO_ID}/ageRatingDeclaration" | jq -c '.data.attributes | with_entries(select(.value != null))'
  echo "== 審查資訊"; api GET "/appStoreVersions/${VERSION_ID}/appStoreReviewDetail" \
    | jq -c '.data.attributes? // null | if . then {contactFirstName, contactLastName, contactEmail, contactPhone, notes: (.notes // "" | .[0:40])} else . end'
  echo "== 價格"; if has_price; then echo '"已設定"'; else echo '"未設定"'; fi
  echo "== 上架地區"; if api GET "/apps/${APP_ID}/appAvailabilityV2" >/dev/null 2>&1; then echo '"已設定"'; else echo '"未設定"'; fi
  exit 0
fi

# upsert_loc KIND PARENT_TYPE PARENT_ID LOCALE ATTRS_JSON：該語系已存在就 PATCH，沒有就建立。
upsert_loc() {
  local kind="$1" parent_type="$2" parent_id="$3" locale="$4" attrs="$5" rel id list
  rel="$( [[ "$kind" == appInfoLocalizations ]] && echo appInfo || echo appStoreVersion )"
  list="$(api GET "/${parent_type}/${parent_id}/${kind}?limit=50")" || exit 1
  id="$(jq -r --arg l "$locale" '[.data[] | select(.attributes.locale == $l)][0].id // empty' <<< "$list")"
  if [[ -n "$id" ]]; then
    api PATCH "/${kind}/${id}" "$(jq -nc --arg k "$kind" --arg id "$id" --argjson a "$attrs" '{data:{type:$k,id:$id,attributes:$a}}')" >/dev/null || exit 1
    echo "    ${locale}：已更新"
  else
    api POST "/${kind}" "$(jq -nc --arg k "$kind" --arg l "$locale" --argjson a "$attrs" --arg r "$rel" --arg rt "$parent_type" --arg p "$parent_id" \
      '{data:{type:$k,attributes:($a + {locale:$l}),relationships:{($r):{data:{type:$rt,id:$p}}}}}')" >/dev/null || exit 1
    echo "    ${locale}：已新增"
  fi
}

echo "==> 第三方內容聲明"
api PATCH "/apps/${APP_ID}" "$(jq -nc --arg id "$APP_ID" --arg c "$(setting .contentRightsDeclaration)" \
  '{data:{type:"apps",id:$id,attributes:{contentRightsDeclaration:$c}}}')" >/dev/null
echo "    $(setting .contentRightsDeclaration)"

echo "==> APP 資訊（名稱、副標題、隱私權政策網址）"
for l in $LOCALES; do
  attrs="$(jq -nc --argjson name "$(text "$l" name)" --argjson sub "$(text "$l" subtitle)" --arg pp "$(setting .privacyPolicyUrl)" \
    '{name:$name, subtitle:$sub, privacyPolicyUrl:$pp} | with_entries(select(.value != null))')"
  upsert_loc appInfoLocalizations appInfos "$INFO_ID" "$l" "$attrs"
done

echo "==> 年齡分級問卷"
AGE_ID="$(api GET "/appInfos/${INFO_ID}/ageRatingDeclaration" | jq -r .data.id)"
api PATCH "/ageRatingDeclarations/${AGE_ID}" "$(jq -c --arg id "$AGE_ID" '{data:{type:"ageRatingDeclarations",id:$id,attributes:.ageRating}}' "$SETTINGS")" >/dev/null
echo "    已填寫（unrestrictedWebAccess=$(setting .ageRating.unrestrictedWebAccess)）"

echo "==> 版本資訊（版權）"
if [[ -n "${ASC_COPYRIGHT:-}" ]]; then
  api PATCH "/appStoreVersions/${VERSION_ID}" "$(jq -nc --arg id "$VERSION_ID" --arg c "$ASC_COPYRIGHT" \
    '{data:{type:"appStoreVersions",id:$id,attributes:{copyright:$c}}}')" >/dev/null
  echo "    ${ASC_COPYRIGHT}"
else
  echo "    略過：沒有 ASC_COPYRIGHT"
fi

echo "==> 版本語系（描述、關鍵字、宣傳文字、新功能、支援與行銷網址）"
# 新功能（whatsNew）第一個上架的版本不能填，API 會拒絕：APP 還沒有任何上架過的版本時略過 whats_new.txt。
released="$(api GET "/apps/${APP_ID}/appStoreVersions?filter%5Bplatform%5D=MAC_OS&filter%5BappStoreState%5D=READY_FOR_SALE,REPLACED_WITH_NEW_VERSION,REMOVED_FROM_SALE,DEVELOPER_REMOVED_FROM_SALE&limit=1" | jq '.data | length')"
[[ "$released" == "0" ]] && echo "    APP 還沒上架過，略過新功能說明"
for l in $LOCALES; do
  w="$(text "$l" whats_new)"; [[ "$released" == "0" ]] && w=null
  attrs="$(jq -nc --argjson d "$(text "$l" description)" --argjson k "$(text "$l" keywords)" --argjson p "$(text "$l" promotional_text)" \
    --argjson w "$w" --arg s "$(setting .supportUrl)" --arg m "$(setting .marketingUrl)" \
    '{description:$d, keywords:$k, promotionalText:$p, whatsNew:$w, supportUrl:$s, marketingUrl:$m} | with_entries(select(.value != null and .value != ""))')"
  upsert_loc appStoreVersionLocalizations appStoreVersions "$VERSION_ID" "$l" "$attrs"
done

echo "==> 審查聯絡人與備註"
review_attrs="$(jq -nc --arg fn "${ASC_REVIEW_FIRST_NAME:-}" --arg ln "${ASC_REVIEW_LAST_NAME:-}" --arg ph "${ASC_REVIEW_PHONE:-}" \
  --arg em "$(setting .reviewContactEmail)" --argjson notes "$(jq -Rs 'rtrimstr("\n")' "$DIR/review_notes.txt")" \
  '{contactFirstName:$fn, contactLastName:$ln, contactPhone:$ph, contactEmail:$em, notes:$notes, demoAccountRequired:false}
   | with_entries(select(.value != ""))')"
REVIEW_ID="$(api GET "/appStoreVersions/${VERSION_ID}/appStoreReviewDetail" | jq -r '.data.id? // empty')"
if [[ -z "$REVIEW_ID" && -z "${ASC_REVIEW_PHONE:-}" ]]; then
  # 建立審查資訊時電話是必填，沒有就整段跳過（備註也寫不進去）。
  echo "    略過：建立審查資訊要有電話，在 .env 設 ASC_REVIEW_PHONE（格式 +886 912345678）後重跑"
elif [[ -n "$REVIEW_ID" ]]; then
  api PATCH "/appStoreReviewDetails/${REVIEW_ID}" "$(jq -nc --arg id "$REVIEW_ID" --argjson a "$review_attrs" \
    '{data:{type:"appStoreReviewDetails",id:$id,attributes:$a}}')" >/dev/null
  echo "    已更新"
else
  api POST /appStoreReviewDetails "$(jq -nc --arg v "$VERSION_ID" --argjson a "$review_attrs" \
    '{data:{type:"appStoreReviewDetails",attributes:$a,relationships:{appStoreVersion:{data:{type:"appStoreVersions",id:$v}}}}}')" >/dev/null
  echo "    已新增"
fi

echo "==> 價格"
if has_price; then
  echo "    已設定，不覆寫"
elif [[ "$(setting .price)" == "free" ]]; then
  FREE_ID="$(api GET "/apps/${APP_ID}/appPricePoints?filter%5Bterritory%5D=USA&limit=200" \
    | jq -r '[.data[] | select((.attributes.customerPrice | tonumber) == 0)][0].id // empty')"
  [[ -n "$FREE_ID" ]] || die "找不到免費的價格點"
  api POST /appPriceSchedules "$(jq -nc --arg app "$APP_ID" --arg pp "$FREE_ID" '{
    data:{type:"appPriceSchedules",relationships:{
      app:{data:{type:"apps",id:$app}},
      baseTerritory:{data:{type:"territories",id:"USA"}},
      manualPrices:{data:[{type:"appPrices",id:"${free}"}]}}},
    included:[{type:"appPrices",id:"${free}",attributes:{startDate:null},
      relationships:{appPricePoint:{data:{type:"appPricePoints",id:$pp}}}}]}')" >/dev/null
  echo "    免費"
fi

echo "==> 上架地區"
if api GET "/apps/${APP_ID}/appAvailabilityV2" >/dev/null 2>&1; then
  echo "    已設定，不覆寫"
elif [[ "$(setting .availability)" == "all" ]]; then
  territories="$(api GET "/territories?limit=200" | jq -c '[.data[].id]')"
  api POST /v2/appAvailabilities "$(jq -nc --arg app "$APP_ID" --argjson ts "$territories" '{
    data:{type:"appAvailabilities",attributes:{availableInNewTerritories:true},relationships:{
      app:{data:{type:"apps",id:$app}},
      territoryAvailabilities:{data:[$ts[] | {type:"territoryAvailabilities",id:("${" + . + "}")}]}}},
    included:[$ts[] | {type:"territoryAvailabilities",id:("${" + . + "}"),attributes:{available:true},
      relationships:{territory:{data:{type:"territories",id:.}}}}]}')" >/dev/null
  echo "    全部 $(jq length <<< "$territories") 個地區，之後新開的地區也自動上架"
fi

echo "==> 完成。還要在網頁做：App Privacy 問卷（選 Data Not Collected）、截圖；送審時選建置"
