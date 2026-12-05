#!/usr/bin/env bash
# 送審與發布前檢查 macOS 成品：私有 API、最低版本、沙盒、Info.plist、隱私清單、圖示、簽章。
# 用法：scripts/preflight-mac.sh [.app 路徑]（預設 dist/macos/Localcove.app）
# 全部通過回傳 0；任何一項失敗回傳 1。只檢查，不修改成品。
set -euo pipefail

cd "$(dirname "$0")/.."
app="${1:-dist/macos/Localcove.app}"
[[ -d "$app" ]] || { echo "找不到 ${app}，先跑 scripts/build-mac.sh" >&2; exit 1; }
plist="$app/Contents/Info.plist"
bin="$app/Contents/MacOS/Localcove"
failed=0
pass() { printf '  ✓ %s\n' "$1"; }
fail() { printf '  ✗ %s\n' "$1"; failed=1; }
warn() { printf '  ! %s\n' "$1"; }
key() { /usr/libexec/PlistBuddy -c "Print :$1" "$plist" 2>/dev/null || true; }

echo "檢查 ${app}"

# 1. 私有 API：已知會被審查抓到的 WebKit 私有設定（見 docs/adr/0015）。
strs="$(strings -a "$bin")"
for k in fullScreenEnabled javaScriptCanAccessClipboard DOMPasteAllowed developerExtrasEnabled allowsPictureInPictureMediaPlayback "setValue:forKey:"; do
  if [[ "$strs" == *"$k"* ]]; then fail "執行檔含私有設定字串：$k"; else pass "沒有 $k"; fi
done

# 2. 最低版本：每個架構的 minos 都要等於 LSMinimumSystemVersion。
min_plist="$(key LSMinimumSystemVersion)"
archs="$(lipo -archs "$bin")"
for a in $archs; do
  minos="$(otool -arch "$a" -l "$bin" | awk '/LC_BUILD_VERSION/{f=1} f && $1=="minos"{print $2; exit}')"
  if [[ "$minos" == "$min_plist" ]]; then pass "$a minos ${minos} 與 Info.plist 一致"; else fail "$a minos ${minos:-?} 與 LSMinimumSystemVersion ${min_plist:-?} 不一致"; fi
done
if [[ " $archs " == *" arm64 "* && " $archs " == *" x86_64 "* ]]; then pass "universal（${archs}）"; else warn "不是 universal（${archs}），送審前用 --universal 建置"; fi

# 3. Info.plist 必要欄位。
bid="$(key CFBundleIdentifier)"
if [[ -n "$bid" && "$bid" != *__* ]]; then pass "CFBundleIdentifier ${bid}"; else fail "CFBundleIdentifier 未替換：${bid}"; fi
for k in CFBundleShortVersionString CFBundleVersion LSApplicationCategoryType NSCameraUsageDescription NSMicrophoneUsageDescription; do
  v="$(key "$k")"
  if [[ -n "$v" && "$v" != *__* ]]; then pass "$k 已設定"; else fail "缺少或未替換 $k"; fi
done
if [[ "$(key ITSAppUsesNonExemptEncryption)" == "false" ]]; then pass "ITSAppUsesNonExemptEncryption = NO"; else fail "缺少 ITSAppUsesNonExemptEncryption"; fi

# 4. 隱私清單。
manifest="$app/Contents/Resources/PrivacyInfo.xcprivacy"
if [[ -f "$manifest" ]] && plutil -lint "$manifest" >/dev/null; then pass "PrivacyInfo.xcprivacy"; else fail "缺少或格式錯誤：PrivacyInfo.xcprivacy"; fi

# 5. 圖示要有 1024×1024（icon_512x512@2x）。
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
icns="$app/Contents/Resources/$(key CFBundleIconFile).icns"
if [[ -f "$icns" ]] && iconutil -c iconset -o "$work/icon.iconset" "$icns" 2>/dev/null && [[ -f "$work/icon.iconset/icon_512x512@2x.png" ]]; then
  pass "圖示含 1024×1024"
else
  fail "圖示缺 1024×1024：${icns}"
fi

# 6. 簽章、hardened runtime 與沙盒。
if codesign --verify --strict "$app" 2>/dev/null; then pass "簽章有效"; else fail "簽章無效"; fi
sign_info="$(codesign -dvv "$app" 2>&1 || true)"
if [[ "$sign_info" =~ flags=0x[0-9a-f]+\([^\)]*runtime ]]; then pass "hardened runtime"; else fail "沒有開 hardened runtime"; fi
ents="$(codesign -d --entitlements - --xml "$app" 2>/dev/null || true)"
for e in com.apple.security.app-sandbox com.apple.security.network.client com.apple.security.network.server; do
  if [[ "$ents" == *"<key>${e}</key><true/>"* ]]; then pass "entitlement ${e}"; else fail "缺少 entitlement ${e}"; fi
done
authority="$(printf '%s\n' "$sign_info" | sed -n 's/^Authority=//p' | head -n1 || true)"
if [[ -n "$authority" ]]; then pass "簽章身分：${authority}"; else warn "ad-hoc 簽章，只能本機測試"; fi

if [[ $failed -ne 0 ]]; then echo "檢查未通過" >&2; exit 1; fi
echo "檢查通過"
