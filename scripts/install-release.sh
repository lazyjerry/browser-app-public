#!/bin/bash
# 下載並安裝 Localcove：從 GitHub Releases 取得最新的已公證 DMG，確認經 Apple 公證後複製到「應用程式」並開啟。
# 重跑即更新到最新版；偏好設定與網站資料存在 App 的沙盒容器，不受影響。
# 這支給使用者安裝發布版用；從原始碼建置後安裝到本機用 scripts/install-mac.sh。
#
# 需求：macOS 13 以上（Apple 晶片或 Intel）。只用系統內建的 curl、hdiutil、spctl、ditto。
#
# 用法：bash install-release.sh [--yes]
#   --yes  Localcove 正在執行時直接結束它再更新；沒加時會詢問，無法詢問（非互動）就停下來。
#
# 環境變數：
#   LOCALCOVE_DMG_URL  DMG 下載網址；沒設時查 GitHub Releases 最新版的 DMG
set -euo pipefail

REPO="lazyjerry/browser-app-public"
BUNDLE_ID="cloud.jlab-app.localcove"
DEST="/Applications/Localcove.app"
ASSUME_YES=0
[ "${1:-}" = "--yes" ] && ASSUME_YES=1

echo "==> 檢查系統"
major="$(sw_vers -productVersion | cut -d. -f1)"
if [ "${major}" -lt 13 ]; then
	echo "✗ 需要 macOS 13 以上，這台是 $(sw_vers -productVersion)" >&2
	exit 1
fi

DMG_URL="${LOCALCOVE_DMG_URL:-}"
if [ -z "${DMG_URL}" ]; then
	echo "==> 查詢最新版"
	# 先存成變數再比對：pipefail 下接 grep 提早結束會讓 curl 收到 SIGPIPE
	release="$(curl -fsSL -H 'Accept: application/vnd.github+json' "https://api.github.com/repos/${REPO}/releases/latest")" || {
		echo "✗ 查不到 ${REPO} 的最新版（網路或 GitHub API 限流），稍後重跑，或用 LOCALCOVE_DMG_URL 指定 DMG 網址" >&2
		exit 1
	}
	DMG_URL="$(printf '%s\n' "${release}" | sed -n 's/.*"browser_download_url": *"\([^"]*\.dmg\)".*/\1/p' | head -n 1)"
	if [ -z "${DMG_URL}" ]; then
		echo "✗ 最新版沒有附 DMG" >&2
		exit 1
	fi
fi

work="$(mktemp -d)"
mounted=""
cleanup() {
	[ -n "${mounted}" ] && hdiutil detach "${mounted}" -quiet || true
	rm -rf "${work}"
}
trap cleanup EXIT

echo "==> 下載 ${DMG_URL}"
curl -fL --progress-bar -o "${work}/Localcove.dmg" "${DMG_URL}"

echo "==> 確認 DMG 經 Apple 公證"
assessment="$(spctl --assess --type open --context context:primary-signature -vv "${work}/Localcove.dmg" 2>&1)" || {
	echo "${assessment}" >&2
	echo "✗ DMG 沒有通過 Gatekeeper 檢查，不安裝" >&2
	exit 1
}
if [[ "${assessment}" != *"source=Notarized Developer ID"* ]]; then
	echo "${assessment}" >&2
	echo "✗ DMG 不是經 Apple 公證的版本，不安裝" >&2
	exit 1
fi

hdiutil attach -nobrowse -readonly -quiet -mountpoint "${work}/mnt" "${work}/Localcove.dmg"
mounted="${work}/mnt"
app="${mounted}/Localcove.app"
assessment="$(spctl --assess --type execute -vv "${app}" 2>&1)" || {
	echo "${assessment}" >&2
	echo "✗ DMG 裡的 App 沒有通過 Gatekeeper 檢查，不安裝" >&2
	exit 1
}
if [ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "${app}/Contents/Info.plist")" != "${BUNDLE_ID}" ]; then
	echo "✗ DMG 裡的 App 不是 Localcove，不安裝" >&2
	exit 1
fi
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "${app}/Contents/Info.plist")"
echo "    Localcove ${version}：已公證"

if pgrep -x Localcove > /dev/null; then
	if [ "${ASSUME_YES}" -ne 1 ]; then
		if [ ! -t 0 ]; then
			echo "✗ Localcove 正在執行。確認可以結束它之後，加上 --yes 重跑" >&2
			exit 1
		fi
		read -r -p "Localcove 正在執行，要結束它並更新嗎？[y/N] " answer
		[[ "${answer}" =~ ^[Yy]$ ]] || { echo "已取消，沒有變更"; exit 1; }
	fi
	echo "==> 結束執行中的 Localcove"
	osascript -e "quit app id \"${BUNDLE_ID}\""
	for _ in $(seq 1 25); do pgrep -x Localcove > /dev/null || break; sleep 0.2; done
	if pgrep -x Localcove > /dev/null; then
		echo "✗ Localcove 沒有結束，請從選單選「結束 Localcove」後重跑" >&2
		exit 1
	fi
fi

if [ -e "${DEST}" ]; then
	# 只覆蓋 Localcove 本身，避免誤刪同名的其他 App
	existing="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "${DEST}/Contents/Info.plist" 2>/dev/null || true)"
	if [ "${existing}" != "${BUNDLE_ID}" ]; then
		echo "✗ ${DEST} 已存在但不是 Localcove（${existing:-讀不到 Bundle ID}），不覆蓋" >&2
		exit 1
	fi
	echo "==> 移除舊版"
	rm -rf "${DEST}"
fi

echo "==> 安裝到 ${DEST}"
ditto "${app}" "${DEST}"
hdiutil detach "${mounted}" -quiet
mounted=""

echo "==> 開啟 Localcove"
open "${DEST}"

cat <<EOF
==> 完成：Localcove ${version}
    按 ⌘, 開啟偏好設定，在「首頁網址」填入本機工具的網址（例如 http://localhost:3000）。
EOF
