#!/usr/bin/env bash
# 用 App Store Connect API 準備 Mac App Store 簽章素材，已存在且可用的會跳過（可重複執行）：
#   1. App ID（bundle id，預設 cloud.jlab-app.localcove）
#   2. Apple Distribution 與 Mac Installer Distribution 憑證：私鑰在本機產生，連同憑證匯入登入鑰匙圈
#   3. Mac App Store 描述檔：下載到 Xcode 的 Provisioning Profiles 目錄，供 scripts/package-mas.sh 使用
# 用法：scripts/mas-signing.sh [--status]
#   --status  只檢查金鑰能不能用、App Store Connect 有沒有這個 bundle id 的 APP 紀錄，不建立任何東西
# 環境變數（沒設時從 .env 讀）：
#   ASC_API_KEY     App Store Connect API 金鑰 ID；.p8 要放在 ~/.appstoreconnect/private_keys/AuthKey_<ID>.p8
#   ASC_API_ISSUER  Issuer ID
#   BUNDLE_ID       預設 cloud.jlab-app.localcove
# 金鑰要是「Admin」角色的團隊金鑰：建立發行用憑證需要 Admin 權限。
# 不處理：App Store Connect 的 APP 紀錄（API 不能新建 APP，要在網頁建立）。
set -euo pipefail
# 要能在 macOS 內建的 bash 3.2 跑：沒有 inherit_errexit，$(...) 裡的函式失敗要自己 exit。
cd "$(dirname "$0")/.."

status_only=0
[[ "${1:-}" == "--status" ]] && status_only=1
BUNDLE_ID="${BUNDLE_ID:-cloud.jlab-app.localcove}"
APP_NAME="Localcove"
PROFILE_NAME="Localcove Mac App Store"
PROFILE_DIR="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

source scripts/lib/asc-api.sh

# ── 檢查模式 ───────────────────────────────────────────────────────────
if [[ $status_only -eq 1 ]]; then
  api GET "/apps?limit=1" >/dev/null || die "金鑰不能用（Key ID、Issuer ID 或 .p8 不對，或金鑰已撤銷）"
  echo "金鑰：可用"
  app="$(api GET "/apps?filter%5BbundleId%5D=${BUNDLE_ID}&limit=1" | jq -r '.data[0].attributes.name // empty')"
  if [[ -n "$app" ]]; then echo "APP 紀錄：${app}"; else echo "APP 紀錄：沒有"; exit 2; fi
  exit 0
fi

# ── 1. App ID ──────────────────────────────────────────────────────────
echo "==> App ID ${BUNDLE_ID}"
bundle="$(api GET "/bundleIds?filter%5Bidentifier%5D=${BUNDLE_ID}&limit=200" \
  | jq -c --arg id "$BUNDLE_ID" '[.data[] | select(.attributes.identifier == $id)][0] // empty')"
if [[ -z "$bundle" ]]; then
  bundle="$(api POST /bundleIds "$(jq -nc --arg id "$BUNDLE_ID" --arg name "$APP_NAME" \
    '{data:{type:"bundleIds",attributes:{identifier:$id,name:$name,platform:"MAC_OS"}}}')" | jq -c .data)"
  echo "    已建立"
else
  echo "    已存在"
fi
BUNDLE_RID="$(jq -r .id <<< "$bundle")"
TEAM_ID="$(jq -r .attributes.seedId <<< "$bundle")"
platform="$(jq -r .attributes.platform <<< "$bundle")"
[[ "$platform" == "MAC_OS" || "$platform" == "UNIVERSAL" ]] || die "App ID 的平台是 ${platform}，不能做 Mac 描述檔；請在 developer.apple.com 改成含 macOS"
echo "    team ${TEAM_ID}"

# ── 2. 憑證 ────────────────────────────────────────────────────────────
# local_identity PATTERN POLICY：印出鑰匙圈裡該 team 符合樣式的第一個有效簽章身分名稱。
local_identity() {
  local list
  if [[ -n "$2" ]]; then list="$(security find-identity -v -p "$2")"; else list="$(security find-identity -v)"; fi
  printf '%s\n' "$list" | sed -n -E "s/.*\"((${1}): .*\(${TEAM_ID}\))\"\$/\1/p" | head -n 1
}
# serial_of NAME：鑰匙圈中該憑證的序號（大寫十六進位、去掉前導 0）。
serial_of() {
  security find-certificate -c "$1" -p "$KEYCHAIN" | openssl x509 -noout -serial | sed -E 's/^serial=0*//' | tr '[:lower:]' '[:upper:]'
}

# ensure_cert TYPE PATTERN POLICY LABEL：確保本機有該類型的可用憑證，印出它在 API 上的 id。
ensure_cert() {
  local type="$1" pattern="$2" policy="$3" label="$4" name serial remote cid pass
  echo "==> ${label}" >&2
  remote="$(api GET "/certificates?filter%5BcertificateType%5D=${type}&limit=200")" || exit 1
  name="$(local_identity "$pattern" "$policy")"
  if [[ -n "$name" ]]; then
    serial="$(serial_of "$name")"
    cid="$(jq -r --arg s "$serial" '[.data[] | select((.attributes.serialNumber | ascii_upcase | ltrimstr("0")) == $s)][0].id // empty' <<< "$remote")"
    if [[ -n "$cid" ]]; then
      echo "    鑰匙圈已有：${name}" >&2
      printf '%s' "$cid"; return 0
    fi
    echo "    鑰匙圈的 ${name} 已不在帳號上（可能被撤銷），改建新的" >&2
  fi
  if [[ "$(jq '.data | length' <<< "$remote")" -gt 0 ]]; then
    echo "    帳號上已有 $(jq '.data | length' <<< "$remote") 張此類憑證，但私鑰不在這台 Mac；另建一張（不影響原本那幾張）" >&2
  fi
  # 私鑰只存在暫存目錄，匯入鑰匙圈後隨暫存目錄刪除。
  openssl genrsa -out "$tmp/$type.key" 2048 2>/dev/null || exit 1
  openssl req -new -key "$tmp/$type.key" -subj "/CN=${APP_NAME} ${type}/C=TW" -out "$tmp/$type.csr" || exit 1
  local created
  created="$(api POST /certificates "$(jq -nc --arg t "$type" --rawfile csr "$tmp/$type.csr" \
    '{data:{type:"certificates",attributes:{certificateType:$t,csrContent:$csr}}}')")" \
    || die "建立${label}失敗；若是數量上限，請到 https://developer.apple.com/account/resources/certificates/list 撤銷不用的那張再重跑"
  cid="$(jq -r .data.id <<< "$created")"
  jq -r .data.attributes.certificateContent <<< "$created" | openssl base64 -d -A > "$tmp/$type.cer" || exit 1
  openssl x509 -inform DER -in "$tmp/$type.cer" -out "$tmp/$type.pem" || exit 1
  # 用系統的 LibreSSL 打包 p12：Homebrew OpenSSL 3 以後的預設加密，macOS 鑰匙圈讀不了。
  pass="$(openssl rand -hex 16)"
  /usr/bin/openssl pkcs12 -export -inkey "$tmp/$type.key" -in "$tmp/$type.pem" -name "${APP_NAME} ${label}" \
    -out "$tmp/$type.p12" -passout "pass:${pass}" || exit 1
  security import "$tmp/$type.p12" -k "$KEYCHAIN" -P "$pass" -T /usr/bin/codesign -T /usr/bin/productbuild -T /usr/bin/productsign >/dev/null \
    || die "${label}已在帳號建立（id ${cid}），但匯入鑰匙圈失敗；私鑰已隨暫存目錄刪除，請到 developer.apple.com 撤銷這張後重跑"
  name="$(local_identity "$pattern" "$policy")"
  [[ -n "$name" ]] || die "${label}已建立並匯入，但鑰匙圈找不到有效身分；確認鑰匙圈有 Apple Worldwide Developer Relations G3 中繼憑證"
  echo "    已建立並匯入：${name}" >&2
  printf '%s' "$cid"
}

DIST_CID="$(ensure_cert DISTRIBUTION 'Apple Distribution' codesigning 'Apple Distribution 憑證')"
ensure_cert MAC_INSTALLER_DISTRIBUTION '3rd Party Mac Developer Installer|Mac Installer Distribution' '' 'Mac Installer Distribution 憑證' >/dev/null

# ── 3. 描述檔 ──────────────────────────────────────────────────────────
echo "==> 描述檔「${PROFILE_NAME}」"
profiles="$(api GET "/profiles?filter%5Bname%5D=$(jq -rn --arg n "$PROFILE_NAME" '$n|@uri')&include=certificates,bundleId&limit=50")"
profile="$(jq -c --arg c "$DIST_CID" --arg b "$BUNDLE_RID" '[.data[]
  | select(.attributes.profileType == "MAC_APP_STORE" and .attributes.profileState == "ACTIVE")
  | select(.relationships.bundleId.data.id == $b)
  | select([.relationships.certificates.data[]?.id] | index($c))][0] // empty' <<< "$profiles")"
if [[ -n "$profile" ]]; then
  echo "    已存在且可用"
else
  # 同名但失效（憑證換過、過期）的描述檔是這支腳本建的，刪掉再建，避免同名混淆。
  for old in $(jq -r '.data[].id' <<< "$profiles"); do
    api DELETE "/profiles/${old}" >/dev/null
    echo "    已刪除失效的同名描述檔 ${old}"
  done
  profile="$(api POST /profiles "$(jq -nc --arg n "$PROFILE_NAME" --arg b "$BUNDLE_RID" --arg c "$DIST_CID" \
    '{data:{type:"profiles",attributes:{name:$n,profileType:"MAC_APP_STORE"},
      relationships:{bundleId:{data:{type:"bundleIds",id:$b}},certificates:{data:[{type:"certificates",id:$c}]}}}}')" | jq -c .data)"
  echo "    已建立"
fi
uuid="$(jq -r .attributes.uuid <<< "$profile")"
mkdir -p "$PROFILE_DIR"
# 移除本機同名的舊描述檔，package-mas.sh 才不會找到多份。
for f in "$PROFILE_DIR"/*.provisionprofile; do
  [[ -f "$f" ]] || continue
  security cms -D -i "$f" > "$tmp/old.plist" 2>/dev/null || continue
  [[ "$(/usr/libexec/PlistBuddy -c 'Print :Name' "$tmp/old.plist" 2>/dev/null)" == "$PROFILE_NAME" ]] && rm -f "$f"
done
jq -r .attributes.profileContent <<< "$profile" | openssl base64 -d -A > "$PROFILE_DIR/${uuid}.provisionprofile"
echo "    已存到 ${PROFILE_DIR}/${uuid}.provisionprofile（到期 $(jq -r .attributes.expirationDate <<< "$profile")）"

echo "==> 完成。下一步：在 App Store Connect 建立 APP 紀錄後，執行 scripts/package-mas.sh"
