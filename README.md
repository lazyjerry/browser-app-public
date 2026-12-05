# Localcove

用 Go 寫的 macOS／Windows 單頁輕量瀏覽器：只顯示偏好設定裡的首頁網址，離開網站的連結交給系統預設瀏覽器，支援子母畫面，網站連不上時顯示 three.js 離線時鐘。

- macOS：系統 WKWebView（自寫 Objective-C 層，只用公開 API；需要 macOS 13.0 以上）
- Windows：Edge WebView2（`go-webview2`，純 Go）

設計決策與踩過的坑見 [docs/adr/](docs/adr/README.md)，進度見 [docs/tasks.md](docs/tasks.md)。

## 下載安裝（macOS）

需要 macOS 13.0 以上，Apple 晶片與 Intel 皆可。App 與 DMG 都以 Developer ID 簽章並經 Apple 公證。沒有自動更新，新版用下面任一種方式重裝即可，偏好設定與網站資料會保留。

### 透過 AI 安裝

把下面這段提示詞貼給 Claude Code、Codex 這類可以執行指令的 AI 工具。它會下載安裝腳本、先讀過內容、檢查需求、在需要時問你，再只執行這個腳本安裝。更新到新版時，同一段提示詞再貼一次即可。

```text
請幫我在這台 Mac 安裝 Localcove（替本機網頁工具開專屬視窗的 App），照下列步驟做：

1. 下載安裝腳本：curl -fsSL https://raw.githubusercontent.com/lazyjerry/browser-app-public/main/scripts/install-release.sh -o /tmp/localcove-install.sh
   先讀過腳本內容，確認它只做檔頭說明的事（從 GitHub Releases 下載最新 DMG、確認 Apple 公證、複製到「應用程式」並開啟），再繼續。
2. 檢查需求：macOS 13 以上（sw_vers -productVersion）。不符合就停下來告訴我，不要自行安裝其他東西或略過檢查。
3. 問我：用 pgrep -x Localcove 看 Localcove 是否正在執行；正在執行就先問我能不能結束它，我同意才在下一步加 --yes。
4. 執行：bash /tmp/localcove-install.sh（我同意結束時加 --yes）。只執行這個腳本，不要修改它，也不要改動下載的 DMG 或 App。
5. 驗證並回報：執行 spctl -a -vv /Applications/Localcove.app、pgrep -x Localcove，回報是否經 Apple 公證、是否正在執行，以及安裝的版本。
6. 提醒我：按 ⌘, 開啟偏好設定，在「首頁網址」填入本機工具的網址，這一步要我自己操作。
```

不透過 AI 也可以自己跑同一個腳本：

```sh
curl -fsSL https://raw.githubusercontent.com/lazyjerry/browser-app-public/main/scripts/install-release.sh -o /tmp/localcove-install.sh
bash /tmp/localcove-install.sh
```

### 手動下載 DMG

1. 到 [Releases](https://github.com/lazyjerry/browser-app-public/releases/latest) 下載 `Localcove-<版本>.dmg`；也可以用 `gh release download --repo lazyjerry/browser-app-public --pattern '*.dmg'`
2. 打開 DMG，把 Localcove 拖進「應用程式」資料夾
3. 開啟 Localcove，按 ⌘, 在「首頁網址」填入本機工具的網址，例如 `http://localhost:3000`

## 功能

| 功能 | 說明 |
|------|------|
| 首頁 | 偏好設定填網址，每次開啟 APP 載入；預設 `http://localhost:4546` |
| 開啟時的視窗 | 預設滿版（保留選單列與 Dock），可改一般視窗 |
| 換頁分流 | 跨網站連結、開新視窗交給預設瀏覽器；可改成任何換頁都交出去 |
| 子母畫面 | macOS 補上 Document PiP，網站可像在 Chrome 一樣開可互動的置頂小視窗（網頁影片的系統子母畫面不支援；Windows 由 WebView2 內建）；另有 APP 層級子母畫面：視窗縮到右下角並置頂，可拖曳或快捷鍵放大縮小，離開或直接結束 APP 時記住大小 |
| 子母畫面網址 | 選填，進入子母畫面時改載入，例如 `http://localhost:4546/?pip=1`（網站自己的精簡版） |
| 離線時鐘 | 首頁連不上時顯示，每 10 秒自動重試，恢復後自動回到網站；畫面上可直接改首頁網址，存檔後用新網址重新連線 |
| 深色模式 | 自動（跟隨系統）、淺色、深色；macOS 網頁也跟著切換 |
| 網址名單 | 白名單、黑名單，`*`、`**` 比對網域、路徑與參數；命中時顯示封鎖頁。語法見 [ADR 0012](docs/adr/0012-url-lists.md) |
| Cookie | 有期限的 cookie 與 localStorage 重開後保留，session cookie 隨 APP 結束清除；macOS 偏好設定可一鍵清除網站資料（[ADR 0011](docs/adr/0011-cookies-website-data.md)） |
| 視窗置頂 | 偏好設定或 macOS「視窗」選單切換，開啟後視窗浮在其他 APP 上（[ADR 0013](docs/adr/0013-always-on-top.md)） |
| 網頁通知 | macOS 網站要求通知時 APP 先詢問，允許後轉成系統通知，點通知回到 APP；偏好設定可移除已記住的網站。Windows 待確認（[ADR 0014](docs/adr/0014-web-notifications.md)） |
| 功能測試 | 偏好設定「功能測試」開啟內建的離線測試頁（`web/diagnostics.html`）：外部連結、檔案上傳、相機與麥克風、通知、剪貼簿、全螢幕、子母畫面、聲音、儲存空間，加上環境資訊 |

## 快捷鍵

| 動作 | macOS | Windows |
|------|-------|---------|
| 偏好設定 | ⌘, | Ctrl+, |
| 重新載入 | ⌘R | F5 |
| 回首頁 | ⇧⌘H | Alt+Home |
| 上一頁／下一頁 | ⌘[／⌘] | Alt+←／→ |
| 在預設瀏覽器開啟目前頁面 | ⇧⌘O | Ctrl+Shift+O |
| 子母畫面模式 | ⇧⌘P | Ctrl+Shift+P |
| 放大／縮小子母畫面 | ⌥⌘=／⌥⌘- | Ctrl+Alt+=／Ctrl+Alt+- |
| 全螢幕 | ⌃⌘F | — |

## 建置

需要 Go（見 `go.mod`）。macOS 版另需 Xcode Command Line Tools。

```bash
scripts/check.sh                 # gofmt、兩平台 go vet、單元測試
scripts/build-mac.sh             # dist/macos/Localcove.app（本機架構、ad-hoc 簽章）
scripts/build-mac.sh --universal # arm64＋x86_64
scripts/build-windows.sh         # dist/windows-amd64、dist/windows-arm64
scripts/install-mac.sh           # 把 dist 的 .app 裝到 /Applications（--build 先重編 universal；INSTALL_DIR 可改位置）
scripts/make-icons.sh            # 改圖示後重產 packaging/icon/ 與 rsrc_windows_*.syso（需 macOS）
```

`scripts/fetch-three.sh` 會在建置時自動確認 `web/vendor/three.module.min.js`（固定 0.170.0，檢查 SHA-256）。

macOS 環境變數：`BUNDLE_ID`（預設 `cloud.jlab-app.localcove`）、`VERSION`（預設 `0.1.0`）、`BUILD_NUMBER`（`CFBundleVersion`，預設同 `VERSION`；上傳 App Store 每次都要遞增）。

### 正式散布（macOS，App Store 外）

事前準備（一次性）：可直接在終端機執行 `scripts/setup-notarization.sh`，精靈會帶你完成下面兩步並送第一次公證；也可以照下面手動做。

1. 帳號持有人（Account Holder）在 Xcode › Settings › Accounts › Manage Certificates 新增「Developer ID Application」憑證。
2. 到 Apple 帳號網站產生 App 專用密碼，存成 notarytool 設定檔（密碼存在鑰匙圈，不寫進腳本）：

```bash
xcrun notarytool store-credentials <設定檔名稱> --apple-id <Apple ID> --team-id <TEAMID>
```

之後每次發布：

```bash
scripts/notarize-mac.sh --profile <設定檔名稱>
```

腳本會以 Developer ID 簽章建置 universal 版、送公證、staple、用 Gatekeeper 檢查，輸出 `dist/macos/Localcove-<版本>.zip` 與 `.dmg`（DMG 也經簽章、公證、staple）。鑰匙圈有多張 Developer ID 憑證時加 `--sign "Developer ID Application: <名稱> (<TEAMID>)"`。送公證前會先跑 `scripts/preflight-mac.sh`（私有 API、最低版本、沙盒、Info.plist、隱私清單、圖示、簽章），也可以單獨對任何 `.app` 執行。上架 Mac App Store 的評估見 [ADR 0006](docs/adr/0006-app-store-feasibility.md)。

### 上架 Mac App Store

事前準備（一次性）：在終端機執行 `scripts/setup-mas.sh`。精靈會帶你建立 App Store Connect API 金鑰（Admin）與 APP 紀錄，這兩項只能在網頁做；App ID、Apple Distribution 與 Mac Installer Distribution 憑證、Mac App Store 描述檔由 `scripts/mas-signing.sh` 透過 API 建立，可重複執行，已存在的會跳過。金鑰的 Key ID 與 Issuer ID 寫在 `.env`，`.p8` 放在 `~/.appstoreconnect/private_keys/`。

之後每次上傳：

```bash
VERSION=<版本> BUILD_NUMBER=<比上次大的建置號碼> scripts/package-mas.sh --upload
```

腳本沿用 `build-mac.sh` 的 universal 建置，只換簽章：嵌入描述檔，entitlements 在 `packaging/entitlements.plist` 之外加上 `com.apple.application-identifier` 與 `com.apple.developer.team-identifier`；再跑 `preflight-mac.sh`，產生 `dist/mas/Localcove-<版本>-<建置>.pkg`，validate 後上傳。不加 `--upload` 只打包，可改用 Transporter 上傳。

上架資料（描述、關鍵字、網址、年齡分級、價格與地區、審查備註）放在 `packaging/appstore/`，改完執行 `scripts/asc-metadata.sh` 寫入 App Store Connect；`--show` 只看目前內容。上傳的版本號（`VERSION`）要跟 App Store Connect 編輯中的版本一致。出新版時先改各語系的 `whats_new.txt`，再執行 `scripts/asc-metadata.sh --version <版本>`：沒有編輯中的版本就建立該版本，並寫入新功能說明。

截圖：`scripts/make-screenshots.sh` 用另一個 bundle id 建置、拍四個場景並合成 2880×1800（需要終端機的「螢幕錄製」權限與 Google Chrome），`scripts/asc-screenshots.sh` 上傳並取代原有的 Mac 截圖。沙盒驗收：`scripts/verify-sandbox.sh`，開預設瀏覽器與檔案選擇視窗自動驗證，檔案讀取、相機與麥克風、通知要照提示點系統授權視窗。送審：`scripts/asc-submit.sh`，先檢查建置、截圖、年齡分級、審查聯絡人再送出，`--build N` 會先等新上傳的建置處理完再掛上；App Privacy 問卷 API 查不到，要自己在網頁發布。要換掉審查中的版本：`scripts/asc-submit.sh --withdraw` 撤回（審查排隊重來），再用 `asc-metadata.sh --version <新版本>` 改版本號、上傳新建置後重新送審。

### Windows 執行需求

需要 Microsoft Edge WebView2 Runtime（Windows 11 內建）。沒有時 APP 會開啟下載頁並提示。

## 設定檔

- macOS：`~/Library/Application Support/Localcove/config.json`
- Windows：`%AppData%\Localcove\config.json`

網站資料（cookie、localStorage）另外存放：macOS 在 `~/Library/HTTPStorages/<bundle id>.binarycookies` 與 `~/Library/WebKit/<bundle id>/`，Windows 在 `%AppData%\Localcove\WebView2`。改 `BUNDLE_ID` 會換一份網站資料。

## 開發用環境變數

| 變數 | 作用 |
|------|------|
| `BROWSER_APP_URL` | 這次啟動改開指定網址，不寫回設定 |
| `BROWSER_APP_DEBUG=1` | 開啟 WebView 開發者工具，每頁載入後印出頁面資訊，並開放 `__baLog`、`__baClick`、`__baDebugCommand` |
| `BROWSER_APP_EVAL` | debug 時額外注入的 JS |
| `BROWSER_APP_DRY_EXTERNAL=1` | 要交給預設瀏覽器的網址只印出、不開啟 |

debug 掛鉤會注入外部網站，正式使用不要開。用法見 [ADR 0008](docs/adr/0008-headless-verification.md)。

## 目錄

```
browser-app/
├── main.go, app.go, config.go, navigation.go, server.go, debug.go   平台無關
├── urlrules.go                                                      網址名單規則
├── platform_darwin.go/.h/.m, docpip.js, notify.js                   macOS 原生層、Document PiP 與網頁通知補丁
├── platform_windows.go, bridge.js                                   Windows
├── rsrc_windows_amd64.syso, rsrc_windows_arm64.syso                 Windows 圖示資源（make-icons.sh 產生）
├── navigation_test.go, urlrules_test.go                             單元測試
├── web/                       內嵌頁面：offline.html、settings.html、blocked.html、clock.js、vendor/three
├── scripts/                   建置與檢查腳本
├── packaging/                 Info.plist、entitlements 與 icon/（APP 圖示，圖形定義在 scripts/makeicon）
└── docs/                      tasks.md、archive/（已完成的任務封存）、app-store-evaluation.md、adr/
```
