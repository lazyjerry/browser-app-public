---
title: 功能測試頁與開發除錯
updated: 2026-11-11
sources:
  - web/diagnostics.html
  - web/settings.html
  - debug.go
  - main.go
  - app.go
  - server.go
  - platform_darwin.go
  - platform_darwin.m
  - platform_windows.go
  - scripts/verify-sandbox.sh
  - scripts/make-screenshots.sh
adr:
  - docs/adr/0008-headless-verification.md
  - docs/adr/0005-local-server-security.md
---

# 功能測試頁與開發除錯

兩件給「確認功能能不能用」的工具：一是給使用者的內建功能測試頁 `web/diagnostics.html`，逐項試網頁常用功能並顯示環境資訊；二是給開發者的環境變數與 debug 掛鉤，讓沒有螢幕錄製與輔助使用權限的環境也能自動驗收。驗收方式的取捨見 [ADR 0008](../../docs/adr/0008-headless-verification.md)。

## 觸發情境

- 使用者在偏好設定「功能測試」區按「開啟功能測試」。
- 開發者或腳本以 `BROWSER_APP_DEBUG`、`BROWSER_APP_EVAL`、`BROWSER_APP_DRY_EXTERNAL`、`BROWSER_APP_URL` 啟動 APP。

## 流程

**功能測試頁**

1. 設定頁把連結設成 `diagnostics.html?token=…&back=…`；頁面是本機伺服器的靜態檔，載入不檢查 token，token 只用來組「返回偏好設定」連結。
2. 每一項按下按鈕後以 `report` 更新右側狀態（未測試、等待、通過、失敗）與下方細節：
   - 開啟預設瀏覽器：`target=_blank` 連到 example.com，走開新視窗的換頁規則交給預設瀏覽器，APP 停在本頁。
   - 檔案上傳：選檔後以 `arrayBuffer` 讀出大小，只在本頁讀取。
   - 相機與麥克風：`getUserMedia({video, audio})`，兩軌都是 `live` 才通過，預覽 5 秒後停止。
   - 網頁通知：`requestPermission` 後送一則 `tag` 固定的通知，`show` 顯示「已顯示」，點通知觸發 `click` 才通過。
   - 剪貼簿：寫入一段帶時間的文字再讀回比對；讀回被擋下時標「可寫入」。
   - 網頁全螢幕：區塊 `requestFullscreen`，3 秒後自動離開。
   - 網頁子母畫面小視窗：`documentPictureInPicture.requestWindow({320×180})`，沒有這個 API 就標「不支援」。
   - 聲音播放：`AudioContext` 播 0.5 秒 880 Hz，狀態是 `running` 才算已播放。
   - 網站資料保存：開頁即把計數 +1 寫進 localStorage，並寫一年期 cookie。
   - 環境資訊：User-Agent、語言、螢幕與倍率、視窗大小、外觀、時區，可一鍵複製。

**debug 啟動（`main` ＋ `setupDebug`）**

1. `BROWSER_APP_DEBUG=1` 時 `newView(true)`：macOS 13.3 以上把 WKWebView 設成可檢閱，Windows 開 WebView2 開發者工具；接著在其他設定都套用完後呼叫 `setupDebug`。
2. `setupDebug` 讀 `BROWSER_APP_DRY_EXTERNAL`，綁定三個函式，再註冊一段每頁主框架都會執行的 user script，最後印出 `[debug] local origin <本機伺服器來源> pid <PID>`。
3. 該 user script 在 `load` 後、只在頂層框架：以 `__baLog` 印出網址、標題、`pictureInPictureEnabled`、是否有 `documentPictureInPicture`、`captureStream`、`Notification` 型別、是否有 Service Worker；接著執行 `BROWSER_APP_EVAL` 的內容，丟例外時印 `eval error: …`。
4. 決定第一頁：有 `BROWSER_APP_URL` 就 `NavigateChecked(該網址)`，否則 `GoHome`。

**無頭驗收**

- `scripts/verify-sandbox.sh`、`scripts/make-screenshots.sh` 以另一個 bundle id 建置，寫一份測試用 `config.json`，帶 `BROWSER_APP_DEBUG=1` 與 `BROWSER_APP_EVAL` 啟動 .app，從 stdout 等特定 `[page]`／`[external]` 字串判斷結果。
- EVAL 用 `sessionStorage` 旗標與 `location.port` 判斷「只在測試站執行一次」，再用 `__baClick` 點畫面座標，或 `__baDebugCommand` 送選單指令。

## 業務規則

- `__baLog(msg)` → stdout 印 `[page] msg`。
- `__baClick(x, y)` → 丟回主執行緒呼叫 `platformDebugClick`；macOS `ba_debug_click` 先把 APP 帶到前景，再對 WKWebView 座標合成一次原生按下與放開，WebKit 視為真的使用者手勢。JS 的 `element.click()` 不算手勢，測需要手勢的 API 必須用這個。
- `__baDebugCommand(n, location.href)` → 丟回主執行緒執行 `App.Command`。指令編號：1 偏好設定、2 回首頁、3 重新載入、4 上一頁、5 下一頁、6 在預設瀏覽器開啟、7 切換子母畫面、8 放大、9 縮小、10 切換視窗置頂。
- macOS 的 `Bind` 只為 debug 掛鉤存在：呼叫 `ba_bind_enable` 註冊 `baBind` 訊息通道，網頁端函式一律回 `Promise.resolve()`、沒有回傳值；`goBindCall` 參數個數不符或 JSON 解不開時只寫 log。
- `BROWSER_APP_DRY_EXTERNAL=1` 只在 debug 模式讀取：`openExternal` 改成印 `[external] <網址>`，不真的開預設瀏覽器。
- `BROWSER_APP_URL` 不需要 debug 模式；只影響這次啟動的第一頁，不寫回設定。它走 `NavigateChecked`，外部網址照樣經網址名單與離線閘門頁。
- `BROWSER_APP_EVAL` 在每一頁主框架都會執行，包括閘門頁、設定頁與內建頁面；跨頁狀態用 `sessionStorage`。
- 驗收時切換子母畫面、置頂、通知權限都會寫入真的設定檔。
- 功能測試頁的通知權限只在這次執行期間有效（見 [網頁通知](notifications.md)）。
- 功能測試頁的「網站資料保存」以 localStorage 計數：內建伺服器每次啟動換一個隨機埠號，來源跟著變，重開 APP 後計數會從 1 重新開始；cookie 不分埠號會保留，但會被新的計數覆寫。

## 例外與平台差異

- debug 掛鉤會注入所有網站（包括外部網站），正式使用不要開，見 [ADR 0005](../../docs/adr/0005-local-server-security.md)。
- Windows：`platformDebugClick` 不做事，`__baClick` 無效；`__baLog`、`__baDebugCommand` 走 go-webview2 的 `Bind`。
- macOS 低於 13.3 時 debug 模式不能用 Web Inspector，其他掛鉤照常。
- 通知、相機與麥克風的系統授權視窗、Document PiP 小視窗的關閉鈕都點不到，要人工操作。
- 功能測試頁的相機、麥克風失敗訊息指向 macOS 的「系統設定 › 隱私權與安全性」；Windows 沒有另寫說明。

## 相關設定

| 設定欄位 | 作用 | 預設 |
|---|---|---|
| `BROWSER_APP_DEBUG`（環境變數） | `1` 開啟開發者工具與 debug 掛鉤 | 未設定 |
| `BROWSER_APP_EVAL`（環境變數） | debug 時每頁 `load` 後額外執行的 JS | 未設定 |
| `BROWSER_APP_DRY_EXTERNAL`（環境變數） | debug 時 `1` 只印不開外部網址 | 未設定 |
| `BROWSER_APP_URL`（環境變數） | 這次啟動改開的網址，不寫回設定 | 未設定 |

## 相關程式

| 位置 | 角色 |
|---|---|
| `web/diagnostics.html` | 功能測試頁與各測試項目 |
| `web/settings.html` | 「開啟功能測試」連結 |
| `debug.go` `setupDebug` | 綁定 `__baLog`、`__baClick`、`__baDebugCommand`，注入每頁回報腳本 |
| `main.go` `main` | 讀 `BROWSER_APP_DEBUG`、`BROWSER_APP_URL` |
| `app.go` `openExternal`、`dryExternal`、`Command` | 只印不開、指令分派 |
| `platform_darwin.go` `newView`、`Bind`、`goBindCall`、`platformDebugClick` | macOS 可檢閱設定與 Bind 實作 |
| `platform_darwin.m` `ba_create`、`ba_bind_enable`、`BABindHandler`、`ba_debug_click` | macOS 原生 Bind 通道與合成點擊 |
| `platform_windows.go` `newView`、`platformDebugClick` | Windows 開發者工具、合成點擊不支援 |
| `scripts/verify-sandbox.sh`、`scripts/make-screenshots.sh` | 以 debug 掛鉤做沙盒驗收與截圖 |
