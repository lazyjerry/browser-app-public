#!/usr/bin/env bash
# 驗收沙盒下的四項功能：開啟預設瀏覽器、檔案上傳、相機與麥克風、網頁通知。
# 用法：scripts/verify-sandbox.sh [--skip-build] [--auto-only]
#   --skip-build  沿用 dist/macos/Localcove.app（要是 BUNDLE_ID=cloud.jlab-app.localcove.shots 建置的）
#   --auto-only   只跑不需要人操作的部分
# 用另一個 bundle id（cloud.jlab-app.localcove.shots）建置，entitlements 與正式版相同，設定與授權不碰正式版。
# 自動段：用除錯掛鉤點跨網站連結，確認預設瀏覽器真的開了網址（本機伺服器收到請求）；點檔案欄位，確認系統的檔案選擇視窗有出現。
# 互動段：相機、麥克風與通知的系統授權視窗不接受程式點擊，要人點；腳本從 APP 輸出判斷結果。
set -euo pipefail
cd "$(dirname "$0")/.."

skip_build=0; auto_only=0
for a in "$@"; do
  case "$a" in
    --skip-build) skip_build=1 ;;
    --auto-only) auto_only=1 ;;
    *) echo "未知參數：$a" >&2; exit 1 ;;
  esac
done
ID="cloud.jlab-app.localcove.shots"
APP="dist/macos/Localcove.app"
PORT=4599
CONTAINER="$HOME/Library/Containers/${ID}"
CONFIG_DIR="$CONTAINER/Data/Library/Application Support/Localcove"

die() { echo "錯誤：$*" >&2; exit 1; }
pass() { printf '  \033[32m✓\033[0m %s\n' "$1"; }
fail() { printf '  \033[31m✗\033[0m %s\n' "$1"; failures=$((failures + 1)); }
failures=0

tmp="$(mktemp -d)"
srv=""; app_pid=""
cleanup() {
  [[ -n "$app_pid" ]] && kill "$app_pid" 2>/dev/null || true
  [[ -n "$srv" ]] && kill "$srv" 2>/dev/null || true
  rm -rf "$tmp"
}
trap cleanup EXIT

if [[ $skip_build -eq 0 ]]; then
  BUNDLE_ID="$ID" scripts/build-mac.sh
fi
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")" == "$ID" ]] || die "${APP} 不是 ${ID} 建置的；拿掉 --skip-build"

python3 -I -m http.server "$PORT" --bind 127.0.0.1 --directory scripts/verify-sandbox >"$tmp/srv.log" 2>&1 &
srv=$!
sleep 1

# launch EVAL_JS：除錯模式啟動（外部網址真的交給預設瀏覽器）。
launch() {
  : > "$tmp/app.log"
  BROWSER_APP_DEBUG=1 BROWSER_APP_EVAL="$1" "$APP/Contents/MacOS/Localcove" >"$tmp/app.log" 2>&1 &
  app_pid=$!
}
quit_app() { [[ -n "$app_pid" ]] && { kill "$app_pid" 2>/dev/null || true; wait "$app_pid" 2>/dev/null || true; app_pid=""; sleep 1; }; }
# wait_log PATTERN SECONDS：等 APP 輸出出現 PATTERN。
wait_log() {
  local i
  for (( i = 0; i < $2; i++ )); do grep -q -- "$1" "$tmp/app.log" && return 0; sleep 1; done
  return 1
}

# 第一次啟動才會建沙盒容器；設定檔目錄要自己建。
if [[ ! -d "$CONTAINER/Data/Library/Application Support" ]]; then launch ""; sleep 6; quit_app; fi
mkdir -p "$CONFIG_DIR"
# 清掉記住的視窗位置（截圖腳本的子母畫面場景會留下小視窗），用預設的 1200×800。
defaults delete "$CONTAINER/Data/Library/Preferences/${ID}.plist" "NSWindow Frame Localcove" >/dev/null 2>&1 || true
jq -n --arg home "http://localhost:${PORT}/" '{homeURL:$home, navPolicy:"cross-origin", pipURL:"", pipWidth:480, pipHeight:270,
  startupWindow:"normal", alwaysOnTop:false, theme:"light", allowlist:[], blocklist:[], allowlistMode:"external", notifications:{}}' \
  > "$CONFIG_DIR/config.json"

echo "==> 自動段"
once() { printf 'if(location.port==="%s"&&!sessionStorage.v){sessionStorage.v=1;setTimeout(function(){%s},2500)}' "$PORT" "$1"; }

launch "$(once "__verifyClick('ext')")"
wait_log '\[verify\] ready' 20 || die "驗收頁沒有載入，APP 輸出：$(tail -5 "$tmp/app.log")"
ok=0
for (( i = 0; i < 15; i++ )); do grep -q 'GET /ext-hit' "$tmp/srv.log" && { ok=1; break; }; sleep 1; done
if [[ $ok -eq 1 ]]; then pass "跨網站連結交給預設瀏覽器，瀏覽器已開啟網址"; else fail "預設瀏覽器沒有開啟網址（APP 輸出：$(grep -i external "$tmp/app.log" | tail -1)）"; fi
quit_app

launch "$(once "__verifyClick('file')")"
wait_log '\[verify\] ready' 20 || die "驗收頁沒有載入"
sleep 5
# 沙盒下的檔案選擇視窗由 Open and Save Panel Service 繪製，但畫面上那個視窗掛在 APP 名下，層級是 modal panel（8）。
cat > "$tmp/panel.swift" <<'EOF'
import CoreGraphics
let pid = Int32(CommandLine.arguments[1])!
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
for w in list where (w[kCGWindowOwnerPID as String] as? Int32) == pid && (w[kCGWindowLayer as String] as? Int) == 8 { print("panel") }
EOF
if swift "$tmp/panel.swift" "$app_pid" 2>/dev/null | grep -q panel; then
  pass "檔案選擇視窗有出現"
else
  fail "沒看到檔案選擇視窗"
fi
quit_app

if [[ $auto_only -eq 1 ]]; then
  echo "==> 結果：$([[ $failures -eq 0 ]] && echo 全部通過 || echo "${failures} 項失敗")"
  exit "$failures"
fi

echo
echo "==> 互動段：請照提示操作，腳本會自動判斷"
# 清掉這個測試 bundle id 之前的相機、麥克風授權，確認第一次詢問的流程。
tccutil reset Camera "$ID" >/dev/null 2>&1 || true
tccutil reset Microphone "$ID" >/dev/null 2>&1 || true
launch ""
wait_log '\[verify\] ready' 20 || die "驗收頁沒有載入"

echo "  [1/3] 檔案上傳：在 Localcove 視窗按「選擇檔案」，挑任何一個檔案按「打開」。"
if wait_log '\[verify\] file ok' 600; then pass "沙盒內讀得到使用者選的檔案：$(grep -o 'file ok.*' "$tmp/app.log" | tail -1)"
else fail "沒有讀到檔案（$(grep -o '\[verify\] file.*' "$tmp/app.log" | tail -1)）"; fi

echo "  [2/3] 相機與麥克風：按「測試相機與麥克風」，網頁與系統詢問時都按「允許」。"
if wait_log '\[verify\] media ' 600 && grep -q '\[verify\] media ok video=live audio=live' "$tmp/app.log"; then pass "相機與麥克風可用"
else fail "相機或麥克風不可用（$(grep -o '\[verify\] media.*' "$tmp/app.log" | tail -1)）"; fi

echo "  [3/3] 網頁通知：按「測試通知」，Localcove 與系統詢問時都按「允許」，通知出現後點一下它。"
if wait_log '\[verify\] notification shown' 600; then pass "通知已顯示"
else fail "通知沒有顯示（$(grep -o '\[verify\] notification.*' "$tmp/app.log" | tail -1)）"; fi
if wait_log '\[verify\] notification clicked' 300; then pass "點通知會回到網頁"
else fail "點通知沒有回到網頁"; fi
quit_app

echo "==> 結果：$([[ $failures -eq 0 ]] && echo 全部通過 || echo "${failures} 項失敗")"
exit "$failures"
