#!/usr/bin/env bash
# 以 Developer ID 簽章、送 Apple 公證、staple，輸出可在 App Store 外散布的 dist/macos/Localcove-<版本>.zip 與 .dmg（DMG 也經簽章、公證、staple）。
# 用法：scripts/notarize-mac.sh --profile <notarytool 設定檔> [--sign "Developer ID Application: 名稱 (TEAMID)"] [--skip-build]
#   --profile     xcrun notarytool store-credentials 存進鑰匙圈的設定檔名稱；也可用環境變數 NOTARY_PROFILE
#   --sign        簽章身分；不帶時自動找鑰匙圈裡唯一的 Developer ID Application 憑證
#   --skip-build  不重新建置，直接公證 dist 現有的成品（必須已用 Developer ID 簽章）
# 環境變數：BUNDLE_ID、VERSION 會傳給 scripts/build-mac.sh。
# 帳號密碼一律存在鑰匙圈的設定檔裡，不寫進腳本或版控。
set -euo pipefail

cd "$(dirname "$0")/.."
profile="${NOTARY_PROFILE:-}"
identity=""
skip_build=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile) profile="$2"; shift 2 ;;
    --sign) identity="$2"; shift 2 ;;
    --skip-build) skip_build=1; shift ;;
    *) echo "未知參數：$1" >&2; exit 1 ;;
  esac
done

app="dist/macos/Localcove.app"

if [[ -z "$profile" ]]; then
  echo "缺少 --profile（或環境變數 NOTARY_PROFILE）。先建立設定檔：" >&2
  echo "  xcrun notarytool store-credentials <設定檔名稱> --apple-id <Apple ID> --team-id <TEAMID>" >&2
  exit 1
fi

# 簽章身分：沒指定就找唯一的 Developer ID Application 憑證。
if [[ -z "$identity" ]]; then
  ids="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"$/\1/p')"
  count=0
  [[ -n "$ids" ]] && count="$(printf '%s\n' "$ids" | wc -l | tr -d ' ')"
  if [[ "$count" -eq 0 ]]; then
    echo "鑰匙圈裡沒有 Developer ID Application 憑證。由帳號持有人（Account Holder）在 Xcode › Settings › Accounts › Manage Certificates 新增，或到 developer.apple.com 建立後匯入。" >&2
    exit 1
  fi
  if [[ "$count" -gt 1 ]]; then
    echo "找到多張 Developer ID Application 憑證，請用 --sign 指定：" >&2
    printf '  %s\n' "$ids" >&2
    exit 1
  fi
  identity="$ids"
fi

# 先確認設定檔可用，免得建置完才發現帳號有問題。
if ! xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1; then
  echo "notarytool 設定檔「${profile}」無法使用（不存在或帳號密碼失效）。重新建立：" >&2
  echo "  xcrun notarytool store-credentials ${profile} --apple-id <Apple ID> --team-id <TEAMID>" >&2
  exit 1
fi

if [[ $skip_build -eq 0 ]]; then
  scripts/build-mac.sh --universal --sign "$identity"
fi
[[ -d "$app" ]] || { echo "找不到 ${app}" >&2; exit 1; }
# 先存成變數再比對：pipefail 下 grep -q 提早結束會讓 codesign 收到 SIGPIPE，整條 pipeline 誤判失敗。
sign_info="$(codesign -dvv "$app" 2>&1 || true)"
if [[ "$sign_info" != *$'\n'"Authority=Developer ID Application"* ]]; then
  echo "${app} 不是用 Developer ID Application 簽章，拿掉 --skip-build 重新建置" >&2
  exit 1
fi

# 私有 API、最低版本、沙盒等檢查沒過就不上傳。
scripts/preflight-mac.sh "$app"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
ditto -c -k --keepParent --noextattr "$app" "$work/submit.zip"

echo "送出公證（通常幾分鐘）…"
# 公證不通過時 notarytool 可能回傳非零；不讓 set -e 中止，改看結果的 status，才抓得到 log。
xcrun notarytool submit "$work/submit.zip" --keychain-profile "$profile" --wait --output-format plist > "$work/result.plist" || true
status="$(plutil -extract status raw "$work/result.plist" 2>/dev/null || echo unknown)"
sub_id="$(plutil -extract id raw "$work/result.plist" 2>/dev/null || echo "")"
if [[ "$status" != "Accepted" ]]; then
  echo "公證未通過：${status}（submission ${sub_id}）" >&2
  [[ -n "$sub_id" ]] && xcrun notarytool log "$sub_id" --keychain-profile "$profile" >&2 || true
  exit 1
fi

xcrun stapler staple "$app"
xcrun stapler validate "$app"
spctl --assess --type execute --verbose=2 "$app"

version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")"
out="dist/macos/Localcove-${version}.zip"
rm -f "$out"
# 不帶延伸屬性：專案放在 Dropbox 時會沾上 com.dropbox.attrs
ditto -c -k --keepParent --noextattr "$app" "$out"
echo "已公證並輸出 ${out}（submission ${sub_id}）"

# DMG 安裝檔：已裝訂的 App 加上「應用程式」捷徑，DMG 本身也用同一張憑證簽章、公證、裝訂。
dmg="dist/macos/Localcove-${version}.dmg"
stage="$work/dmg"
mkdir -p "$stage"
ditto --noextattr "$app" "$stage/Localcove.app"
ln -s /Applications "$stage/Applications"
rm -f "$dmg"
hdiutil create -volname Localcove -srcfolder "$stage" -fs HFS+ -format UDZO -ov "$dmg" >/dev/null
codesign --force --sign "$identity" --timestamp "$dmg"

echo "送出 DMG 公證…"
xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait --output-format plist > "$work/dmg-result.plist" || true
status="$(plutil -extract status raw "$work/dmg-result.plist" 2>/dev/null || echo unknown)"
sub_id="$(plutil -extract id raw "$work/dmg-result.plist" 2>/dev/null || echo "")"
if [[ "$status" != "Accepted" ]]; then
  echo "DMG 公證未通過：${status}（submission ${sub_id}）" >&2
  [[ -n "$sub_id" ]] && xcrun notarytool log "$sub_id" --keychain-profile "$profile" >&2 || true
  exit 1
fi
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
spctl --assess --type open --context context:primary-signature --verbose=2 "$dmg"
echo "已公證並輸出 ${dmg}（submission ${sub_id}）"
shasum -a 256 "$out" "$dmg"
