---
title: 建置與 App Store 外散布
updated: 2026-12-05
sources:
  - scripts/check.sh
  - scripts/build-mac.sh
  - scripts/build-windows.sh
  - scripts/fetch-three.sh
  - scripts/make-icons.sh
  - scripts/makeicon/main.go
  - scripts/install-mac.sh
  - scripts/install-release.sh
  - scripts/setup-notarization.sh
  - scripts/notarize-mac.sh
  - scripts/preflight-mac.sh
  - packaging/Info.plist
  - packaging/entitlements.plist
  - packaging/PrivacyInfo.xcprivacy
  - packaging/icon/
adr:
  - docs/adr/0004-offline-gate-three-clock.md
  - docs/adr/0006-app-store-feasibility.md
  - docs/adr/0007-windows-webview2.md
  - docs/adr/0015-own-wkwebview-layer.md
---

# 建置與 App Store 外散布

開發者在本機做交付前檢查、編出 macOS `.app` 與 Windows `.exe`、重產圖示、安裝到本機，以及用 Developer ID 簽章＋公證（notarization）產出可在 App Store 外散布的 zip 與 DMG。全部由 `scripts/` 下的 shell script 執行，腳本一律先 `cd` 到專案根。Mac App Store 上架另見 [Mac App Store 上架](app-store.md)。

## 觸發情境

- 交付前：`scripts/check.sh`。
- 本機試用：`scripts/build-mac.sh`、`scripts/install-mac.sh`；Windows 交叉編譯：`scripts/build-windows.sh`。
- 換圖示：`scripts/make-icons.sh [master.png]`。
- 第一次正式散布：`scripts/setup-notarization.sh`（互動精靈）；之後每次發布：`scripts/notarize-mac.sh --profile <設定檔>`。
- 使用者安裝或更新發布版：`scripts/install-release.sh [--yes]`（README「透過 AI 安裝」的提示詞也只呼叫這支）。
- 對任何 `.app` 做送審前檢查：`scripts/preflight-mac.sh [.app]`；`notarize-mac.sh`、`package-mas.sh` 也會自動呼叫。

## 流程

### 交付前檢查（check.sh）

1. `gofmt -l .` 有輸出就列出檔名並結束碼 1。
2. `go vet ./...`（本機平台），再以 `GOOS=windows GOARCH=amd64 CGO_ENABLED=0` 跑一次 `go vet`。
3. `go test ./...`，全過印「檢查通過」。

### macOS 建置（build-mac.sh）

1. 解析 `--universal`、`--sign <身分>`；未知參數直接結束。讀 `BUNDLE_ID`、`VERSION`、`BUILD_NUMBER`，最低版本固定 `MIN_MACOS=13.0`。
2. 以 `CGO_CFLAGS`／`CGO_LDFLAGS` 帶 `-mmacosx-version-min=13.0`。不用 `MACOSX_DEPLOYMENT_TARGET`：它不在 Go 建置快取的鍵裡，會連到舊目標編出的 cgo 物件。
3. 跑 `scripts/fetch-three.sh` 確認 three.js。
4. 清掉並重建 `dist/macos/Localcove.app`。`--universal` 時分別編 arm64、amd64 再 `lipo -create`；否則只編 `go env GOARCH`。編譯參數 `-trimpath -ldflags "-s -w"`。
5. 以 `sed` 把 `packaging/Info.plist` 的 `__BUNDLE_ID__`、`__VERSION__`、`__MIN_MACOS__`、`__BUILD__` 換掉，有 `COPYRIGHT`（沒設時讀 `.env` 的 `ASC_COPYRIGHT`）就加上 `NSHumanReadableCopyright`（「關於」視窗的版權字串），`plutil -lint` 驗證；複製 `AppIcon.icns` 與 `PrivacyInfo.xcprivacy` 到 `Resources/`。
6. 簽章一律帶 `--options runtime` 與 `packaging/entitlements.plist`：沒給 `--sign` 做 ad-hoc（`-`），有給再加 `--timestamp`。最後 `codesign --verify --strict`。

### Windows 建置（build-windows.sh）

1. 先跑 `fetch-three.sh`。參數是架構清單，不帶時編 amd64 與 arm64。
2. 每個架構 `CGO_ENABLED=0`、`-ldflags "-s -w -H windowsgui"`（不跳主控台），輸出 `dist/windows-<arch>/Localcove.exe`。
3. 結尾提示使用者電腦需要 WebView2 Runtime。

### three.js 與圖示

- `fetch-three.sh`：版本鎖 0.170.0 並比對 SHA-256。`web/vendor/three.module.min.js` 已存在且雜湊相符就跳過；否則從 jsDelivr 下載到暫存檔，雜湊不符拒絕寫入並結束碼 1。
- `make-icons.sh`：`go run ./scripts/makeicon` 依 `packaging/icon/source.png`（或參數傳入的新 master）輸出 16～1024 各尺寸。`makeicon` 的 `render` 先裁掉 imagegen 主圖外圍的離群像素，再把圖形縮進 1024 畫布的 824×824 安全區。接著 `iconutil` 產 `AppIcon.icns`、另存 `AppIcon-1024.png`（上架用），再以 `go-winres` 產 `rsrc_windows_amd64.syso`、`rsrc_windows_arm64.syso`。全部成功後才把新 master 複製成 `source.png`。

### 本機安裝（install-mac.sh）

1. `--build` 時先 `build-mac.sh --universal`；否則用 `dist/macos/Localcove.app`，不存在就結束。
2. 驗簽章；目標位置有執行中的 Localcove 就用 `osascript` 結束它並等 1 秒。
3. 刪掉舊 bundle，`ditto --noextattr` 複製（避開 Dropbox 沾上的延伸屬性），再驗一次簽章。

### 公證散布

一次性準備 `setup-notarization.sh`（五個階段，可中斷後重跑，已完成的會跳過）：

1. 開 developer.apple.com 讓使用者貼 Team ID（須符合 10 碼大寫英數字），並問 Apple ID。
2. 鑰匙圈找不到該 team 的 Developer ID Application 憑證時，引導在 Xcode › Settings › Accounts › Manage Certificates 建立；只有帳號持有人（Account Holder）建得出來。
3. notarytool 設定檔不可用時，引導產生 App 專用密碼。
4. `xcrun notarytool store-credentials` 由 notarytool 自己詢問密碼並存進鑰匙圈。
5. 確認後直接呼叫 `notarize-mac.sh` 送第一次公證；失敗只記進摘要，修正後單獨重跑。

每次發布 `notarize-mac.sh`：

1. 設定檔取 `--profile`，沒有就讀 `NOTARY_PROFILE`，都沒有就結束並印出 `store-credentials` 指令。
2. 沒給 `--sign` 時，從鑰匙圈找唯一一張 Developer ID Application；零張或多張都結束。
3. 建置前先以 `notarytool history` 確認設定檔可用，免得建完才發現帳號失效。
4. 除非 `--skip-build`，執行 `build-mac.sh --universal --sign <身分>`；接著確認簽章 Authority 是 Developer ID Application，再跑 `preflight-mac.sh`。
5. 打包暫存 zip，`notarytool submit --wait` 以 plist 輸出。狀態不是 `Accepted` 就印出 submission 的 log 並結束碼 1。
6. `stapler staple`、`stapler validate`、`spctl --assess`，最後依 `CFBundleShortVersionString` 輸出 `dist/macos/Localcove-<版本>.zip`。
7. 把已裝訂的 App 與「應用程式」捷徑做成 `dist/macos/Localcove-<版本>.dmg`（HFS+、UDZO），用同一張憑證加時間戳簽章，再送公證；不是 `Accepted` 就印 log 並結束碼 1。通過後 `stapler staple`、`stapler validate`、`spctl --assess --type open`，最後印出 zip 與 DMG 的 SHA-256。

### 使用者安裝發布版（install-release.sh）

1. `sw_vers` 主版本低於 13 就結束碼 1。
2. 沒設 `LOCALCOVE_DMG_URL` 時查 GitHub API 的 `lazyjerry/browser-app-public` 最新 Release，取第一個 `.dmg` 附件網址；查不到或沒有 DMG 就結束碼 1。
3. 下載到暫存目錄，`spctl --type open` 要通過且是 `Notarized Developer ID`；掛載後 App 也要通過 `spctl --type execute`，Bundle ID 要是 `cloud.jlab-app.localcove`，任一項不符就不安裝。
4. Localcove 正在執行（`pgrep -x Localcove`）時：有 `--yes` 直接以 bundle id 結束它；沒有就在終端機詢問，非互動模式直接結束碼 1，請使用者確認後加 `--yes` 重跑。5 秒內沒結束也結束碼 1。
5. `/Applications/Localcove.app` 已存在且 Bundle ID 相同才刪掉舊版；Bundle ID 不同就不覆蓋。`ditto` 複製後卸載 DMG，`open` 開啟。

## 業務規則

- Developer ID 版與 MAS 版共用同一份 entitlements（含沙盒），ad-hoc 建置也套用，本機測試才跟正式版一致（ADR 0006、0015）。
- `preflight-mac.sh` 只檢查不修改，任一項 ✗ 就結束碼 1，兩項只警告：
  - 執行檔不得含 WebKit 私有設定字串（`fullScreenEnabled`、`developerExtrasEnabled`、`setValue:forKey:` 等）。
  - 每個架構的 `minos` 要等於 `LSMinimumSystemVersion`；不是 universal 只警告。
  - Info.plist 的 `CFBundleIdentifier`、版本、類別、相機與麥克風用途說明都要已替換（不含 `__`），`ITSAppUsesNonExemptEncryption` 必須是 false。
  - `PrivacyInfo.xcprivacy` 存在且格式正確；圖示含 1024×1024。
  - 簽章有效、hardened runtime、entitlements 含 `app-sandbox`、`network.client`、`network.server`；ad-hoc 只警告。
- `network.server` 少了會整個白畫面：本機伺服器是設定頁與離線頁的基礎（ADR 0006）。
- three.js 不能升到 r171 以上：之後的 `three.module.min.js` 會再 import `three.core.min.js`，單檔內嵌會壞（ADR 0004）。
- Windows 圖示資源 ID 固定為 1，`platform_windows.go` 以 `IconId` 載入。
- 公證帳密只存在鑰匙圈的 notarytool 設定檔，不寫進腳本、`.env` 或版控。
- `install-release.sh` 以 curl 下載，DMG 不帶隔離標記，裝好的 App 不會被 App Translocation；偏好設定與網站資料在沙盒容器，重裝不受影響。

## 例外與平台差異

- `make-icons.sh`、`build-mac.sh`、公證與安裝都需要 macOS（`iconutil`、`codesign`、`xcrun`）；Windows 版可在 macOS 交叉編譯，不需要 cgo。
- Windows 版只確認過交叉編譯與 `go vet`，尚未實機驗收；Microsoft Store 封裝尚未評估（ADR 0006、0007）。
- `notarytool submit` 失敗時不讓 `set -e` 中斷，改看結果 plist 的 `status`，才抓得到 log。
- 比對 `codesign -dvv` 輸出時先存成變數：`pipefail` 下 `grep -q` 提早結束會讓 `codesign` 收到 SIGPIPE 而誤判失敗。
- 改 `BUNDLE_ID` 等於換一個沙盒容器，設定與網站資料都是另一份。
- 只有一張 Developer ID 憑證時才能省略 `--sign`；`setup-notarization.sh` 依 Team ID 篩選，`notarize-mac.sh` 不篩 team。

## 相關設定

| 設定欄位 | 作用 | 預設 |
|---|---|---|
| `BUNDLE_ID` | 寫入 `CFBundleIdentifier` | `cloud.jlab-app.localcove` |
| `VERSION` | 寫入 `CFBundleShortVersionString`，也決定公證 zip 與 DMG 檔名 | `0.1.0` |
| `BUILD_NUMBER` | 寫入 `CFBundleVersion` | 同 `VERSION` |
| `COPYRIGHT` | 寫入 `NSHumanReadableCopyright`；含個人姓名，不進版控 | `.env` 的 `ASC_COPYRIGHT`，都沒有就不加 |
| `NOTARY_PROFILE` | notarytool 設定檔名稱 | `notarize-mac.sh` 無預設；`setup-notarization.sh` 為 `localcove-notary` |
| `INSTALL_DIR` | `install-mac.sh` 的安裝位置 | `/Applications` |
| `LOCALCOVE_DMG_URL` | `install-release.sh` 的 DMG 網址 | GitHub Releases 最新版的 DMG |
| `install-release.sh --yes` | 執行中時直接結束再更新 | 詢問，非互動就停下 |
| `build-mac.sh --universal`／`--sign` | universal binary／正式簽章身分 | 本機架構／ad-hoc |
| `notarize-mac.sh --sign`／`--skip-build` | 指定 Developer ID 身分／公證現有成品 | 自動找唯一一張／重新建置 |
| `packaging/entitlements.plist` | app-sandbox、network.client、network.server、files.user-selected.read-only、device.camera、device.audio-input | 全開 |
| `packaging/Info.plist` | ATS 允許網頁內容任意載入與本機網路、相機與麥克風用途說明、非豁免加密 false、類別 productivity | — |
| `packaging/PrivacyInfo.xcprivacy` | 不追蹤、不收集資料；宣告 FileTimestamp（C617.1）、SystemBootTime（35F9.1）、UserDefaults（CA92.1） | — |

## 相關程式

| 位置 | 角色 |
|---|---|
| `scripts/check.sh` | gofmt、兩平台 vet、單元測試 |
| `scripts/build-mac.sh` 的 `build` | 編譯、組 bundle、簽章 |
| `scripts/build-windows.sh` | Windows 交叉編譯 |
| `scripts/fetch-three.sh` 的 `sum` | 下載並驗證 three.js |
| `scripts/make-icons.sh`、`scripts/makeicon/main.go` 的 `render` | 圖示裁切、縮放與各平台輸出 |
| `scripts/install-mac.sh` | 安裝到本機 |
| `scripts/install-release.sh` | 使用者下載並安裝已公證的發布版 |
| `scripts/setup-notarization.sh` 的 `devid_identity`、`profile_ok` | 公證一次性準備精靈 |
| `scripts/notarize-mac.sh` | 正式簽章、公證、staple、輸出 zip 與 DMG |
| `scripts/preflight-mac.sh` 的 `pass`、`fail`、`warn` | 送審與發布前檢查 |
