#!/usr/bin/env bash
# 打包 Mac App Store 上傳用的 .pkg 到 dist/mas/，可選擇直接上傳到 App Store Connect。
# 用法：scripts/package-mas.sh [--profile 檔案] [--app-sign 憑證] [--installer-sign 憑證] [--skip-build] [--upload]
#   --profile         Mac App Store provisioning profile；不帶時到 Xcode 的 Provisioning Profiles 目錄
#                     找 application-identifier 等於 <Team ID>.<BUNDLE_ID> 且未過期的 macOS App Store profile
#   --app-sign        APP 簽章憑證；不帶時自動找該 team 唯一一張「Apple Distribution」或「3rd Party Mac Developer Application」
#   --installer-sign  .pkg 簽章憑證；不帶時自動找該 team 唯一一張「3rd Party Mac Developer Installer」或「Mac Installer Distribution」
#   --skip-build      沿用 dist/macos/Localcove.app，不重新建置
#   --upload          打包後先 validate 再上傳（會把建置送到 Apple，請確認版本號再加）
# 環境變數：
#   VERSION、BUILD_NUMBER、BUNDLE_ID   傳給 build-mac.sh；BUILD_NUMBER 每次上傳都要比上一次大
#   上傳認證二選一：
#     ASC_API_KEY＋ASC_API_ISSUER（可寫在 .env）  App Store Connect API 金鑰；.p8 放在 ~/.appstoreconnect/private_keys/AuthKey_<KEY>.p8
#     ASC_USERNAME（可寫在 .env）       Apple ID；App 專用密碼存在鑰匙圈項目 ASC_KEYCHAIN_ITEM（預設 localcove-altool）
#
# 執行檔與 Developer ID 版完全相同，只換簽章：MAS 版多嵌 provisioning profile，entitlements 多兩個鍵
# com.apple.application-identifier 與 com.apple.developer.team-identifier。這兩個鍵不能放進 Developer ID 版
# （沒有對應 profile 的 APP 會被系統拒絕啟動），所以在這裡以 packaging/entitlements.plist 為底臨時加上。
set -euo pipefail
cd "$(dirname "$0")/.."

profile=""
app_identity=""
installer_identity=""
skip_build=0
upload=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile) profile="$2"; shift 2 ;;
    --app-sign) app_identity="$2"; shift 2 ;;
    --installer-sign) installer_identity="$2"; shift 2 ;;
    --skip-build) skip_build=1; shift ;;
    --upload) upload=1; shift ;;
    *) echo "未知參數：$1" >&2; exit 1 ;;
  esac
done
export BUNDLE_ID="${BUNDLE_ID:-cloud.jlab-app.localcove}"
export VERSION="${VERSION:-0.1.0}"
export BUILD_NUMBER="${BUILD_NUMBER:-$VERSION}"
KEYCHAIN_ITEM="${ASC_KEYCHAIN_ITEM:-localcove-altool}"
PROFILE_DIR="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"

die() { echo "錯誤：$*" >&2; exit 1; }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# profile_field 印出 provisioning profile 的某個欄位（PlistBuddy 路徑），沒有就印空字串。
profile_field() {
  security cms -D -i "$1" > "$tmp/pp.plist" 2>/dev/null || return 0
  /usr/libexec/PlistBuddy -c "Print $2" "$tmp/pp.plist" 2>/dev/null || true
}

# is_mas_profile 判斷是不是可用的 macOS App Store profile：平台 OSX、沒有裝置清單、未過期、App ID 符合 BUNDLE_ID。
is_mas_profile() {
  local f="$1" team appid exp
  [[ "$(profile_field "$f" ':Platform:0')" == "OSX" ]] || return 1
  [[ -z "$(profile_field "$f" ':ProvisionedDevices')" ]] || return 1
  [[ "$(profile_field "$f" ':ProvisionsAllDevices')" != "true" ]] || return 1
  team="$(profile_field "$f" ':TeamIdentifier:0')"
  appid="$(profile_field "$f" ':Entitlements:com.apple.application-identifier')"
  [[ "$appid" == "${team}.${BUNDLE_ID}" ]] || return 1
  # plutil 以 ISO 8601（UTC）輸出日期，字串直接比大小即可。
  exp="$(plutil -extract ExpirationDate raw -o - "$tmp/pp.plist" 2>/dev/null || true)"
  [[ -n "$exp" && "$exp" > "$(date -u +%Y-%m-%dT%H:%M:%SZ)" ]]
}

# ── provisioning profile ───────────────────────────────────────────────
if [[ -z "$profile" ]]; then
  found=()
  if [[ -d "$PROFILE_DIR" ]]; then
    for f in "$PROFILE_DIR"/*.provisionprofile "$PROFILE_DIR"/*.mobileprovision; do
      [[ -f "$f" ]] && is_mas_profile "$f" && found+=("$f")
    done
  fi
  (( ${#found[@]} > 0 )) || die "找不到 ${BUNDLE_ID} 的 Mac App Store provisioning profile；先跑 scripts/setup-mas.sh，或用 --profile 指定"
  (( ${#found[@]} == 1 )) || { printf '  %s\n' "${found[@]}" >&2; die "找到多份符合的 profile，請用 --profile 指定其中一份"; }
  profile="${found[0]}"
fi
[[ -f "$profile" ]] || die "profile 不存在：$profile"
is_mas_profile "$profile" || die "不是 ${BUNDLE_ID} 可用的 Mac App Store profile（平台、App ID、類型或期限不符）：$profile"
TEAM_ID="$(profile_field "$profile" ':TeamIdentifier:0')"
echo "==> profile：$(profile_field "$profile" ':Name')（team ${TEAM_ID}）"

# ── 簽章憑證 ───────────────────────────────────────────────────────────
# find_identity 從 security find-identity 的輸出找該 team 唯一一張符合樣式的憑證。
find_identity() {
  local list pattern="$1" policy="$2" matches
  if [[ -n "$policy" ]]; then
    list="$(security find-identity -v -p "$policy")"
  else
    list="$(security find-identity -v)"
  fi
  matches="$(printf '%s\n' "$list" | sed -n -E "s/.*\"((${pattern}): .*\(${TEAM_ID}\))\"\$/\1/p" | sort -u)"
  [[ -n "$matches" ]] || return 0
  [[ "$(printf '%s\n' "$matches" | wc -l | tr -d ' ')" == "1" ]] || { printf '%s\n' "$matches" >&2; die "找到多張符合「${pattern}」的憑證，請用參數指定"; }
  printf '%s' "$matches"
}
[[ -n "$app_identity" ]] || app_identity="$(find_identity 'Apple Distribution|3rd Party Mac Developer Application' codesigning)"
[[ -n "$app_identity" ]] || die "鑰匙圈找不到 team ${TEAM_ID} 的 Apple Distribution 憑證；先跑 scripts/setup-mas.sh"
[[ -n "$installer_identity" ]] || installer_identity="$(find_identity '3rd Party Mac Developer Installer|Mac Installer Distribution' '')"
[[ -n "$installer_identity" ]] || die "鑰匙圈找不到 team ${TEAM_ID} 的 Mac Installer Distribution 憑證；先跑 scripts/setup-mas.sh"
echo "==> APP 簽章：${app_identity}"
echo "==> pkg 簽章：${installer_identity}"

# ── 上傳認證（先檢查，免得建置完才發現不能上傳）─────────────────────────
auth=()
if [[ $upload -eq 1 ]]; then
  # 沒設的 ASC_* 從 .env 補，不覆寫環境變數。
  env_value() { [[ -f .env ]] && sed -n -E "s/^$1=//p" .env | tail -n 1 | tr -d "\"'" || true; }
  ASC_API_KEY="${ASC_API_KEY:-$(env_value ASC_API_KEY)}"
  ASC_API_ISSUER="${ASC_API_ISSUER:-$(env_value ASC_API_ISSUER)}"
  ASC_USERNAME="${ASC_USERNAME:-$(env_value ASC_USERNAME)}"
  if [[ -n "$ASC_API_KEY" ]]; then
    [[ -n "$ASC_API_ISSUER" ]] || die "有 ASC_API_KEY 時也要設 ASC_API_ISSUER"
    auth=(--api-key "$ASC_API_KEY" --api-issuer "$ASC_API_ISSUER")
  else
    [[ -n "${ASC_USERNAME:-}" ]] || die "--upload 需要 ASC_API_KEY＋ASC_API_ISSUER，或 ASC_USERNAME＋鑰匙圈項目 ${KEYCHAIN_ITEM}；先跑 scripts/setup-mas.sh"
    auth=(-u "$ASC_USERNAME" -p "@keychain:${KEYCHAIN_ITEM}")
  fi
fi

# ── 建置與重新簽章 ─────────────────────────────────────────────────────
if [[ $skip_build -eq 0 ]]; then
  scripts/build-mac.sh --universal
fi
src="dist/macos/Localcove.app"
[[ -d "$src" ]] || die "找不到 ${src}，拿掉 --skip-build 重新建置"
[[ "$(lipo -archs "$src/Contents/MacOS/Localcove")" == *arm64* && "$(lipo -archs "$src/Contents/MacOS/Localcove")" == *x86_64* ]] \
  || die "${src} 不是 universal；拿掉 --skip-build 重新建置"
plist_version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$src/Contents/Info.plist")"
plist_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$src/Contents/Info.plist")"
plist_bundle="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$src/Contents/Info.plist")"
[[ "$plist_bundle" == "$BUNDLE_ID" ]] || die "${src} 的 bundle id 是 ${plist_bundle}，不是 ${BUNDLE_ID}；拿掉 --skip-build 重新建置"

out="dist/mas"
app="$out/Localcove.app"
pkg="$out/Localcove-${plist_version}-${plist_build}.pkg"
rm -rf "$out"
mkdir -p "$out"
ditto "$src" "$app"
cp "$profile" "$app/Contents/embedded.provisionprofile"

ent="$tmp/entitlements.plist"
cp packaging/entitlements.plist "$ent"
/usr/libexec/PlistBuddy -c "Add :com.apple.application-identifier string ${TEAM_ID}.${BUNDLE_ID}" "$ent"
/usr/libexec/PlistBuddy -c "Add :com.apple.developer.team-identifier string ${TEAM_ID}" "$ent"
codesign --force --timestamp --options runtime --entitlements "$ent" --sign "$app_identity" "$app"
codesign --verify --strict "$app"

scripts/preflight-mac.sh "$app"

productbuild --component "$app" /Applications --sign "$installer_identity" "$pkg"
pkgutil --check-signature "$pkg" >/dev/null || die ".pkg 簽章檢查失敗：$pkg"
echo "==> 已輸出 ${pkg}（版本 ${plist_version}，建置 ${plist_build}）"

# ── 上傳 ───────────────────────────────────────────────────────────────
if [[ $upload -eq 0 ]]; then
  echo "未上傳。要上傳：加 --upload 重跑（可配 --skip-build），或用 Transporter APP 拖入 ${pkg}"
  exit 0
fi
echo "==> validate"
xcrun altool --validate-app -f "$pkg" -t macos "${auth[@]}"
echo "==> upload"
xcrun altool --upload-app -f "$pkg" -t macos "${auth[@]}"
echo "==> 已上傳。處理完成後會出現在 App Store Connect › TestFlight（通常 10～30 分鐘）"
