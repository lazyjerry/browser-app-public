---
title: 啟動與載入首頁
updated: 2026-11-12
sources:
  - main.go
  - app.go
  - config.go
  - server.go
  - platform_darwin.go
  - platform_windows.go
  - web/offline.html
adr:
  - docs/adr/0004-offline-gate-three-clock.md
  - docs/adr/0005-local-server-security.md
  - docs/adr/0009-startup-window.md
  - docs/adr/0012-url-lists.md
  - docs/adr/0015-own-wkwebview-layer.md
---

# 啟動與載入首頁

使用者開啟 APP 時，依序讀設定、起本機頁面伺服器、建 WebView 視窗、套用偏好設定，最後透過離線閘門頁載入首頁。「回首頁」指令與子母畫面網址也走同一條 `GoHome`／`NavigateChecked` 路徑。

## 觸發情境

- 使用者開啟 APP（`main.go` 的 `main`）。
- 開發時設定環境變數 `BROWSER_APP_URL`，這次啟動改開指定網址。
- 執行中的「回首頁」、在本機頁按「重新載入」、切換子母畫面（呼叫同一組函式，細節見各自文件）。

## 流程

1. `main.go` 的 `init` 先 `runtime.LockOSThread()`，把 main goroutine 釘在主執行緒；WebView 的 UI 呼叫都必須在主執行緒。
2. `loadConfigStore`（`config.go`）讀設定檔；失敗就 `fatal`。
3. `startLocalServer`（`server.go`）在 `127.0.0.1` 隨機埠起本機伺服器並產生 token；失敗就 `fatal`。
4. 讀 `BROWSER_APP_DEBUG`，等於 `1` 時以 debug 模式呼叫 `newView` 建視窗與 WebView（兩平台預設 1200×800）。
5. 建 `App`，指定給全域 `theApp`（cgo 回呼靠它找回 App）。
6. `platformSetup` 接上平台層：macOS 呼叫 `ba_setup`（delegate、選單、通知）並注入 `docpip.js`；Windows 綁定 `__baDecide`、`__baCommand`、`__baCheck` 並注入 `bridge.js`。
7. 依目前設定套用開啟時視窗（`platformStartupWindow`，細節見 [ADR 0009](../../docs/adr/0009-startup-window.md)）、外觀（`platformApplyTheme`）、置頂（`platformSetOnTop`）、通知權限（`platformSetNotifications`）。
8. 註冊 `store.OnSave`：之後每次存檔都在主執行緒重新套用外觀、置頂與通知權限。
9. `srv.OnClearData(theApp.ClearWebsiteData)` 接上清除網站資料；debug 模式再呼叫 `setupDebug`。
10. 決定第一個頁面：`BROWSER_APP_URL` 有值就 `NavigateChecked(該網址)`，否則 `GoHome()`。
11. `view.Run()` 進入事件迴圈，直到 APP 結束。

### GoHome 與 NavigateChecked（`app.go`）

- `GoHome` 取設定的 `HomeURL`；空字串時直接載入 `OfflineURL("")`（離線頁提示去填首頁），否則交給 `NavigateChecked`。
- `NavigateChecked(target)` 依序判斷：
  1. `target` 空字串 → 改呼叫 `GoHome`。
  2. `srv.IsLocal(target)`（origin 等於本機伺服器）→ 直接載入，不探測。
  3. `listBlockReason` 判定被黑名單或白名單擋下 → 載入 `BlockedURL(target, reason, rule)` 封鎖頁。
  4. 其他 → 載入 `OfflineURL(target)`，交給離線閘門頁。

### 離線閘門頁（`web/offline.html`）

- `target` 是 `http://` 或 `https://` 開頭才呼叫 `/api/probe` 探測；否則直接顯示離線畫面與「沒有指定網址，請到偏好設定填寫首頁網址。」。
- 探測成功 → `location.replace(target)`，閘門頁不留在上一頁紀錄。
- 探測失敗 → 顯示 three.js 時鐘、倒數 10 秒後重試；畫面上可直接改首頁網址（存檔後以新網址重走閘門）。完整行為見 [ADR 0004](../../docs/adr/0004-offline-gate-three-clock.md)。

## 業務規則

- 外部網址一律先經閘門頁探測，APP 內建頁面（本機伺服器 origin）不探測、不比對名單。
- 名單判定在 Go 端先做：被擋下的網址不進閘門頁，直接顯示封鎖頁。
- `/api/probe`（`server.go` 的 `probe`）：連不上、逾時（4 秒）、TLS 錯誤、HTTP 5xx 算不能用；4xx 視為伺服器活著，照樣載入。
- `BROWSER_APP_URL` 只影響這次啟動，不寫回設定，也不經 `normalizeWebURL` 正規化。
- 設定檔裡的 `HomeURL` 經 `normalizeConfig` 保證非空且未被名單擋下，所以 `GoHome` 的空字串分支正常不會走到。

## 例外與平台差異

- 設定檔不存在、JSON 壞掉或正規化失敗 → 靜默改用 `defaultConfig()`，APP 照常開啟。設定目錄取不到等讀檔錯誤才會 `fatal`。
- `fatal` 先寫 log，再用 `platformAlert` 跳原生警告視窗，最後 `os.Exit(1)`。
- Windows 沒裝 WebView2 Runtime：`newView` 先用預設瀏覽器開下載頁，再回傳錯誤，`main` 以 `fatal` 顯示「找不到 Microsoft Edge WebView2 Runtime，請安裝後再開啟。」。
- `BROWSER_APP_URL` 省略 scheme（例如 `example.com`）時不會被補上，閘門頁因不是 http／https 開頭而不探測，停在離線畫面。
- 載入網站後才斷線：由主框架載入失敗回呼 `HandleLoadFailed` 導回閘門頁（不在本流程內）。

## 相關設定

| 設定欄位 | 作用 | 預設 |
|---|---|---|
| `homeURL` | 啟動與回首頁載入的網址 | `http://localhost:4546` |
| `startupWindow` | 開啟時滿版或一般視窗 | `maximized` |
| `theme`、`alwaysOnTop`、`notifications` | 啟動時套用，存檔後經 `OnSave` 重套 | `auto`、`false`、空 |
| `allowlist`、`blocklist`、`allowlistMode` | `NavigateChecked` 的名單判定 | 空、空、`external` |
| 環境變數 `BROWSER_APP_URL` | 這次啟動改開指定網址 | 未設定 |
| 環境變數 `BROWSER_APP_DEBUG` | `1` 時開 debug 模式 | 未設定 |

## 相關程式

| 位置 | 角色 |
|---|---|
| `main.go` 的 `main`、`fatal` | 啟動順序、致命錯誤處理 |
| `app.go` 的 `GoHome`、`NavigateChecked` | 首頁與外部網址的進入點 |
| `config.go` 的 `loadConfigStore` | 讀設定、壞檔備份成 `.bak` 後退回預設 |
| `server.go` 的 `startLocalServer`、`OfflineURL`、`BlockedURL`、`IsLocal`、`probe` | 閘門頁網址與探測 |
| `web/offline.html` 的 `check`、`tick` | 探測、轉址、倒數重試 |
| `platform_darwin.go`、`platform_windows.go` 的 `newView`、`platformSetup`、`platformStartupWindow` | 平台視窗建立與初始化 |
