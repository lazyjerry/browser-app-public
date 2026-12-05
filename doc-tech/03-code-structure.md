---
title: 程式碼結構
updated: 2026-12-05
sources:
  - main.go
  - app.go
  - config.go
  - navigation.go
  - urlrules.go
  - server.go
  - debug.go
  - platform_darwin.go
  - platform_darwin.h
  - platform_darwin.m
  - platform_windows.go
  - bridge.js
  - docpip.js
  - notify.js
  - web/
  - scripts/
  - packaging/
  - site/
adr:
  - docs/adr/0001-tech-stack.md
  - docs/adr/0015-own-wkwebview-layer.md
---

# 程式碼結構

所有 Go 原始碼都在專案根的 `package main`，沒有子套件；平台差異靠檔名後綴（`_darwin`、`_windows`）的 build tag 分開。新增、刪除或改名頂層檔案與目錄時要更新這份。

## 目錄總覽

```
<專案根>/
├── main.go                 進入點：組裝 App、套用設定、開首頁、跑事件迴圈
├── app.go                  App 物件與 View 介面；導覽、指令、子母畫面、通知權限、清除資料
├── config.go               Config 欄位、預設值、正規化驗證、讀寫 config.json
├── navigation.go           換頁判斷（純函式，可單元測試）
├── urlrules.go             網址白名單／黑名單的語法解析與比對
├── server.go               本機 HTTP 伺服器：內嵌 web/、token 驗證、設定／探測／主題／清資料 API
├── debug.go                BROWSER_APP_DEBUG=1 時的除錯掛鉤
├── platform_darwin.go      macOS：darwinView、cgo 呼叫與 go… 回呼、注入腳本組裝
├── platform_darwin.h/.m    macOS：自寫 WKWebView 層（Objective-C、MRC），視窗、選單、delegate、浮動視窗、通知
├── platform_windows.go     Windows：windowsView（go-webview2）、Win32 視窗操作
├── bridge.js               Windows 注入腳本：換頁、開新視窗、快捷鍵交給 Go
├── docpip.js               macOS 注入腳本：補 Document Picture-in-Picture API
├── notify.js               macOS 注入腳本：以自製 Notification 轉系統通知
├── *_test.go               單元測試（app、config、navigation、urlrules）
├── rsrc_windows_*.syso     Windows 圖示資源（make-icons.sh 產生）
├── web/                    內建頁面（go:embed）
├── scripts/                建置、檢查、發布、上架、官網腳本
├── packaging/              Info.plist、entitlements、隱私清單、圖示、App Store 上架資料
├── site/                   產品官網（靜態）
├── docs/                   ADR、任務清單、樣板、App Store 評估、施工筆記
└── doc-tech/               本技術文件
```

## Go 主程式

| 檔案 | 主要型別／函式 | 職責 |
|---|---|---|
| `main.go` | `main`、`fatal` | 依序：讀設定 → 啟動本機伺服器 → 建 View → 套用視窗、外觀、置頂、通知權限 → 註冊存檔與清資料回呼 → 開首頁 → `view.Run()` |
| `app.go` | `View`、`Command`、`App`、`theApp` | 平台無關的行為中樞；原生層的事件最後都進 `App` 的方法 |
| `config.go` | `Config`、`ConfigStore`（`Save`、`Update`）、`mergeConfigJSON`、`normalizeConfig`、`normalizeWebURL`、`normalizeNotifications` | 設定的唯一來源；存檔串行、`Update` 以目前設定為底合併，存檔時正規化與驗證，存成功後觸發 `OnSave` 回呼 |
| `navigation.go` | `NavKind`、`NavDecision`、`decideNavigation`、`externalAllowed` | 決定一次換頁是留在 APP、交給預設瀏覽器，還是擋下 |
| `urlrules.go` | `urlPattern`、`queryCond` 與名單比對函式 | 名單規則的解析與比對 |
| `server.go` | `LocalServer`、`startLocalServer`、`handleConfig`、`handleProbe`、`handleTheme`、`handleClearData`、`probe` | 提供內建頁面與 API；產生帶 token 的設定頁、離線頁、封鎖頁網址 |
| `debug.go` | `setupDebug` | 除錯模式的頁面資訊輸出與測試掛鉤 |

### `App` 的方法分群

| 分群 | 方法 |
|---|---|
| 導覽 | `GoHome`、`NavigateChecked`、`CheckLoaded`、`HandleNavigation`、`HandleLoadFailed`、`showBlocked`、`openExternal` |
| 指令 | `Command`、`ToggleOnTop` |
| 子母畫面 | `TogglePip`、`ScalePip`、`InPip`、`rememberPipSize`、`WillTerminate`、`scalePipSize` |
| 通知與資料 | `SetNotificationPermission`、`NotificationPermissions`、`ClearWebsiteData` |

## 平台層

兩個平台實作同一組函式，`App` 只呼叫這組函式，不直接碰原生 API：

| 函式 | 作用 |
|---|---|
| `newView`、`platformSetup` | 建立 WebView、註冊注入腳本與回呼 |
| `platformStartupWindow`、`platformSetOnTop`、`platformApplyTheme` | 開啟時視窗、置頂、外觀 |
| `platformSetFloating`、`platformFloatingGeometry`、`platformResizeFloating` | 子母畫面浮動視窗 |
| `platformReload`、`platformBack`、`platformForward`、`platformOpenExternal` | 導覽指令與交給預設瀏覽器 |
| `platformSetNotifications`、`platformClearWebsiteData` | 通知權限、清除網站資料（Windows 為空實作或回錯誤） |
| `platformAlert`、`platformDebugClick` | 錯誤對話框、除錯用合成點擊 |

macOS 的原生事件經 cgo 匯出的回呼回到 Go：`goDecideNavigation`、`goLoadFailed`、`goMenuCommand`、`goNotifyDecided`、`goWillTerminate`、`goWebsiteDataCleared`。`platform_darwin.m` 以全域變數持有唯一的視窗與 WebView（單視窗架構），`BADelegate` 負責導覽、UI、視窗與通知 delegate。

**跨檔一致性**：指令編號在 `app.go` 的 `Command`、`platform_darwin.m` 的 `kCmd…`、`bridge.js` 的 `CMD` 三處相同；換頁種類在 `navigation.go` 的 `NavKind` 與 `bridge.js` 相同。改一處要三處一起改。

## 內建頁面 `web/`

| 檔案 | 用途 |
|---|---|
| `offline.html`、`clock.js` | 離線閘門：探測目標、離線時顯示 three.js 時鐘、重試、改首頁網址 |
| `settings.html` | 偏好設定 |
| `blocked.html` | 名單擋下時的封鎖頁 |
| `diagnostics.html` | 功能測試頁 |
| `app.css` | 內建頁面共用樣式（含深淺色） |
| `vendor/` | three.js，建置時下載，不進版控 |

## 腳本 `scripts/`

| 分群 | 腳本 |
|---|---|
| 檢查與建置 | `check.sh`、`build-mac.sh`、`build-windows.sh`、`fetch-three.sh`、`make-icons.sh`（`makeicon/`）、`install-mac.sh`、`install-release.sh` |
| App Store 外散布 | `setup-notarization.sh`、`notarize-mac.sh`、`preflight-mac.sh` |
| Mac App Store | `setup-mas.sh`、`mas-signing.sh`、`package-mas.sh`、`asc-metadata.sh`、`asc-screenshots.sh`、`make-screenshots.sh`、`asc-submit.sh`、`verify-sandbox.sh`（`verify-sandbox/`）、`lib/asc-api.sh`、`lib/window-id.swift` |
| 產品官網 | `deploy-site.sh`、`update-site-content.sh`、`test-site.sh`、`test-site.py`、`render-site-share-image.py` |

## 測試

- `navigation_test.go`：換頁判斷的各種組合。
- `urlrules_test.go`：名單語法與比對。
- `app_test.go`：通知權限合併（內建頁的權限只放記憶體，不寫回設定）。
- `config_test.go`：`/api/config` 的合併語意、壞設定檔備份、本機與區網網址補 `http://`。
- 原生層與 UI 行為沒有單元測試，靠除錯掛鉤做無頭驗收，或人工驗收（[ADR 0008](../docs/adr/0008-headless-verification.md)、`docs/tasks.md`）。
