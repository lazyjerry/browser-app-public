---
title: Cookie 與網站資料
updated: 2026-11-11
sources:
  - main.go
  - app.go
  - server.go
  - config.go
  - platform_darwin.go
  - platform_darwin.m
  - platform_windows.go
  - web/settings.html
adr:
  - docs/adr/0011-cookies-website-data.md
---

# Cookie 與網站資料

APP 使用 WebView 預設的持久資料儲存，網站的登入狀態（有期限的 cookie）與 localStorage 在重開 APP 後保留。macOS 偏好設定另有「清除網站資料」按鈕，一次清掉所有網站的 cookie、儲存空間與快取，立即生效。

## 觸發情境

- 網站寫入 cookie、localStorage、IndexedDB，或 WebView 自己快取資源（保存規則）。
- 使用者在偏好設定「網站資料」區按「清除網站資料」並確認（清除流程，僅 macOS）。

## 流程

**保存**

1. macOS `ba_create` 用全新的 `WKWebViewConfiguration` 建立 WKWebView，沒有指定資料儲存，使用系統預設的持久儲存（`defaultDataStore`）。
2. Windows `newView` 把 WebView2 的 `DataPath` 指到 `configDir()` 底下的 `WebView2` 資料夾。

**清除（macOS）**

1. 設定頁先跳 `confirm`「確定要清除所有網站資料嗎？」，取消就不做事；確認後按鈕停用、顯示「清除中…」。
2. 設定頁送 `POST /api/clear-data?token=…`。
3. `LocalServer.handleClearData` 檢查 token（不符回 403）、方法（非 POST 回 405），取出 `OnClearData` 註冊的函式；還沒註冊回 503「尚未就緒」。
4. `main` 啟動時已用 `srv.OnClearData(theApp.ClearWebsiteData)` 註冊。`App.ClearWebsiteData` 在 HTTP goroutine 上執行，把原生操作 `Dispatch` 回主執行緒，然後等結果，最多 15 秒。
5. `platformClearWebsiteData`（macOS）記下完成回呼 `clearDataDone`，呼叫 `ba_clear_website_data`。
6. `ba_clear_website_data` 對 WKWebView 目前的 `websiteDataStore` 呼叫 `removeDataOfTypes:`，類型是 `allWebsiteDataTypes`、時間從 `distantPast` 起，等於全部清除。
7. WebKit 完成回呼在主執行緒呼叫 `goWebsiteDataCleared`，取出並清空 `clearDataDone` 後回報成功。
8. `handleClearData` 成功回 `{"ok": true}`，失敗回 500 與錯誤訊息；設定頁顯示「已清除」或錯誤文字，按鈕恢復可按。

## 業務規則

- 有 `Max-Age`／`Expires` 的 cookie 重開後保留；沒有期限的 session cookie 隨 APP 結束清除，跟一般瀏覽器相同。localStorage 保留。
- 只靠 session cookie 的登入，每次開 APP 都要重新登入；「記住我」類的登入可跨次開啟沿用。
- 清除範圍：所有網站的 cookie（含記憶體中的 session cookie）、localStorage、IndexedDB、快取等全部類型；APP 內建頁面（`127.0.0.1`）的資料也一併清掉。
- 清除立即生效、不用按儲存、不用重開 APP；已開著的頁面不會自動重新載入。
- 偏好設定檔與網站通知權限不受清除影響，兩者存在 `config.json`，不在網站資料裡。
- 同時只允許一次清除：前一次還沒完成時，`platformClearWebsiteData` 直接回「正在清除，請稍候」。
- 等超過 15 秒回「清除逾時，請稍後再試」；原生清除仍在背景進行，完成前再按會得到「正在清除，請稍候」。
- cookie 不分埠號：`localhost:4546` 與 `localhost:4600` 共用 `localhost` 的 cookie；localStorage 則依來源（含埠號）分開。

## 例外與平台差異

- 資料位置（macOS，依 bundle id）：cookie 在 `~/Library/HTTPStorages/<bundle id>.binarycookies`，localStorage、IndexedDB、快取在 `~/Library/WebKit/<bundle id>/`。
- 上架 Mac App Store 開沙盒後，資料搬進 `~/Library/Containers/<bundle id>/`；從 Developer ID 版改裝 MAS 版不會帶過舊的登入狀態。
- 改 `BUNDLE_ID` 建置等於換一份網站資料，所有網站變成未登入；沒包成 .app 直接執行時也是另一份（[ADR 0011](../../docs/adr/0011-cookies-website-data.md)）。
- Windows 資料在 `%AppData%\Localcove\WebView2`；`configDir()` 失敗時 `DataPath` 留空，由 WebView2 自己決定位置。
- Windows 不支援清除：`platformClearWebsiteData` 直接回「Windows 尚未支援清除網站資料」，設定頁以 User-Agent 判斷是 Windows 時隱藏整個「網站資料」區。需要時結束 APP 後手動刪除資料夾。
- Windows 的保存行為尚未實機驗證。

## 相關設定

| 設定欄位 | 作用 | 預設 |
|---|---|---|
| 無 | 保存規則與清除都不受偏好設定欄位控制 | — |

建置時的 `BUNDLE_ID` 環境變數決定 macOS 網站資料的位置（預設 `cloud.jlab-app.localcove`）。

## 相關程式

| 位置 | 角色 |
|---|---|
| `app.go` `ClearWebsiteData` | 丟回主執行緒、等原生完成或 15 秒逾時 |
| `server.go` `OnClearData`、`handleClearData` | `/api/clear-data` 端點與 token 檢查 |
| `main.go` `main` | 把 `ClearWebsiteData` 註冊給本機伺服器 |
| `platform_darwin.go` `platformClearWebsiteData`、`goWebsiteDataCleared` | 防重入與完成回呼 |
| `platform_darwin.m` `ba_create`、`ba_clear_website_data` | 預設持久儲存與 `removeDataOfTypes:` |
| `platform_windows.go` `newView`、`platformClearWebsiteData` | WebView2 資料夾與「尚未支援」 |
| `config.go` `configDir` | 設定與 Windows WebView2 資料夾的上層目錄 |
| `web/settings.html` | 清除按鈕、確認對話框與結果顯示 |
