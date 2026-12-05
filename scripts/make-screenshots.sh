#!/usr/bin/env bash
# 產生 App Store 截圖（2880×1800 PNG，RGB 無透明）到 dist/screenshots/<語系>/01-main.png…
# 用法：scripts/make-screenshots.sh [--skip-build]
#   --skip-build  沿用 dist/macos/Localcove.app（要是 BUNDLE_ID=cloud.jlab-app.localcove.shots 建置的）
# 需要：終端機有「螢幕錄製」權限、Retina 主螢幕、Google Chrome。
# 流程：用另一個 bundle id 建置（設定與網站資料在自己的沙盒容器，不碰正式版），在 127.0.0.1 起示範網頁，
# 每個場景寫好設定檔後啟動 APP、用除錯掛鉤切到該畫面（docs/adr/0008-headless-verification.md）、拍下視窗，
# 最後用 Chrome headless 把視窗截圖與說明文字合成到 packaging/appstore/screenshots/frame.html。
set -euo pipefail
cd "$(dirname "$0")/.."

skip_build=0
[[ "${1:-}" == "--skip-build" ]] && skip_build=1
SHOTS_ID="cloud.jlab-app.localcove.shots"
SRC="packaging/appstore/screenshots"
OUT="dist/screenshots"
PORT=4599
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
APP="dist/macos/Localcove.app"
CONTAINER="$HOME/Library/Containers/${SHOTS_ID}"
CONFIG_DIR="$CONTAINER/Data/Library/Application Support/Localcove"

die() { echo "錯誤：$*" >&2; exit 1; }
[[ -x "$CHROME" ]] || die "找不到 Google Chrome"

tmp="$(mktemp -d)"
srv=""
app_pid=""
cleanup() {
  [[ -n "$app_pid" ]] && kill "$app_pid" 2>/dev/null || true
  [[ -n "$srv" ]] && kill "$srv" 2>/dev/null || true
  rm -rf "$tmp"
}
trap cleanup EXIT

swiftc -O -o "$tmp/window-id" scripts/lib/window-id.swift 2>/dev/null || die "編譯 window-id.swift 失敗"

if [[ $skip_build -eq 0 ]]; then
  BUNDLE_ID="$SHOTS_ID" scripts/build-mac.sh
fi
[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Contents/Info.plist")" == "$SHOTS_ID" ]] \
  || die "${APP} 不是 ${SHOTS_ID} 建置的；拿掉 --skip-build"

python3 -I -m http.server "$PORT" --bind 127.0.0.1 --directory "$SRC/demo" >/dev/null 2>&1 &
srv=$!
sleep 1

# launch EVAL_JS：啟動 APP（除錯模式、外部網址只印不開），印出 PID。
launch() {
  BROWSER_APP_DEBUG=1 BROWSER_APP_DRY_EXTERNAL=1 BROWSER_APP_EVAL="$1" \
    "$APP/Contents/MacOS/Localcove" >"$tmp/app.log" 2>&1 &
  app_pid=$!
}
quit_app() {
  [[ -n "$app_pid" ]] || return 0
  kill "$app_pid" 2>/dev/null || true
  wait "$app_pid" 2>/dev/null || true
  app_pid=""
  sleep 1
}

# 第一次啟動才會建立沙盒容器，先空跑一次；設定檔目錄要等第一次存檔才有，自己建。
if [[ ! -d "$CONTAINER/Data/Library/Application Support" ]]; then
  launch ""
  sleep 6
  quit_app
fi
[[ -d "$CONTAINER/Data/Library/Application Support" ]] || die "沙盒容器沒有建立：$CONTAINER"
mkdir -p "$CONFIG_DIR"

# scene NAME HOME THEME EVAL_JS WAIT：寫設定、啟動、等待、拍視窗。
scene() {
  local name="$1" home="$2" theme="$3" js="$4" wait="$5" wid
  jq -n --arg home "$home" --arg theme "$theme" --arg pip "http://localhost:${PORT}/?pip=1" '{
    homeURL:$home, navPolicy:"cross-origin", pipURL:$pip, pipWidth:420, pipHeight:250,
    startupWindow:"normal", alwaysOnTop:false, theme:$theme,
    allowlist:[], blocklist:[], allowlistMode:"external", notifications:{}}' > "$CONFIG_DIR/config.json"
  # 清掉上次記住的視窗位置：子母畫面場景結束時會把小視窗的大小存下來。
  defaults delete "$CONTAINER/Data/Library/Preferences/${SHOTS_ID}.plist" "NSWindow Frame Localcove" >/dev/null 2>&1 || true
  echo "==> 場景 ${name}"
  launch "$js"
  sleep "$wait"
  wid="$("$tmp/window-id" "$app_pid")" || { cat "$tmp/app.log" >&2; die "找不到 ${name} 的視窗"; }
  screencapture -x -l "$wid" "$OUT/raw/${name}.png"
  quit_app
}

rm -rf "$OUT"
mkdir -p "$OUT/raw"
once() { printf 'if(!sessionStorage.shot&&location.port==="%s"){sessionStorage.shot=1;setTimeout(function(){%s},1500)}' "$PORT" "$1"; }

scene main     "http://localhost:${PORT}/" light "" 6
scene clock    "http://localhost:4598/"    dark  "" 8
scene settings "http://localhost:${PORT}/" light "$(once '__baDebugCommand(1, location.href)')" 8
scene pip      "http://localhost:${PORT}/" light "$(once '__baDebugCommand(7, location.href)')" 8

# ── 合成 ────────────────────────────────────────────────────────────────
uri() { jq -rn --arg s "$1" '$s|@uri'; }
n=0
for scene_name in $(jq -r '.scenes[]' "$SRC/captions.json"); do
  n=$((n + 1))
  for locale in zh-Hant en-US; do
    mkdir -p "$OUT/$locale"
    title="$(jq -r --arg l "$locale" --arg s "$scene_name" '.[$l][$s][0]' "$SRC/captions.json")"
    sub="$(jq -r --arg l "$locale" --arg s "$scene_name" '.[$l][$s][1]' "$SRC/captions.json")"
    out="$OUT/$locale/$(printf '%02d' "$n")-${scene_name}.png"
    url="file://$PWD/$SRC/frame.html?scene=${scene_name}&title=$(uri "$title")&sub=$(uri "$sub")&img=$(uri "file://$PWD/$OUT/raw/${scene_name}.png")"
    "$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=2 --window-size=1440,900 \
      --allow-file-access-from-files --virtual-time-budget=4000 --user-data-dir="$tmp/chrome" \
      --screenshot="$tmp/frame.png" "$url" >/dev/null 2>&1
    [[ "$(sips -g pixelWidth -g pixelHeight "$tmp/frame.png" | awk '/pixel/{printf "%s ", $2}')" == "2880 1800 " ]] \
      || die "合成尺寸不是 2880×1800：$(sips -g pixelWidth -g pixelHeight "$tmp/frame.png" | tail -2 | tr -s ' ')"
    # App Store 不收透明通道：有 alpha 就經 JPEG（品質 100）轉一次去掉。
    if [[ "$(sips -g hasAlpha "$tmp/frame.png" | awk '/hasAlpha/{print $2}')" == "yes" ]]; then
      sips -s format jpeg -s formatOptions 100 "$tmp/frame.png" --out "$tmp/frame.jpg" >/dev/null
      sips -s format png "$tmp/frame.jpg" --out "$out" >/dev/null
    else
      cp "$tmp/frame.png" "$out"
    fi
    echo "    ${out}"
  done
done
echo "==> 完成。上傳：scripts/asc-screenshots.sh"
