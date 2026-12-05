---
title: 離線閘門與時鐘
updated: 2026-11-12
sources:
  - server.go
  - app.go
  - config.go
  - web/offline.html
  - web/clock.js
  - web/settings.html
  - platform_darwin.m
  - platform_darwin.go
  - platform_windows.go
adr:
  - docs/adr/0004-offline-gate-three-clock.md
  - docs/adr/0005-local-server-security.md
---

# 離線閘門與時鐘

APP 要開外部網址前，先導到本機的離線閘門頁 `offline.html` 探測目標：連得上就換過去，連不上就留下來顯示 three.js 時鐘、每 10 秒重試，畫面上也能直接改首頁網址。由啟動、回首頁、設定存檔等導覽動作觸發；macOS 在網站內載入失敗時也會導回閘門頁。

## 觸發情境

- 經過 `App.NavigateChecked` 的外部網址，且沒有被網址名單擋下：啟動、回首頁（`App.GoHome`）、進出子母畫面時的子母畫面網址、開發用環境變數 `BROWSER_APP_URL`。
- 偏好設定存檔成功、或按「返回」：`web/settings.html` 以 `gate()` 導到閘門頁。
- macOS 主框架載入失敗：`didFailProvisionalNavigation` → `goLoadFailed` → `App.HandleLoadFailed`。
- 使用者在閘門頁按「立即重試」、倒數結束自動重試、送出首頁網址表單。

## 流程

1. `App.NavigateChecked` 依序判斷：網址空白改走 `GoHome`；本機頁（`LocalServer.IsLocal`）直接載入；名單擋下改載入封鎖頁（見 [url-lists.md](url-lists.md)）；其餘載入 `LocalServer.OfflineURL(target)`，即 `offline.html?token=…&target=…`。
2. 閘門頁先看 `target` 是否以 `http://` 或 `https://` 開頭；不是就直接顯示離線畫面，狀態列提示「沒有指定網址，請到偏好設定填寫首頁網址」，不探測。
3. `check()` 呼叫 `/api/probe?token=…&url=target`。`LocalServer.handleProbe` 驗 token、用 `normalizeWebURL` 檢查網址，再交給 `probe` 實際送出 GET，回傳 `{ ok, error }`。
4. `ok` 為 true → `location.replace(target)` 換到網站，閘門頁不留在上一頁紀錄。
5. 探測失敗（含 fetch 本身失敗）→ `showOffline`：收起「連線中…」，顯示畫布與面板，錯誤訊息放在狀態列的 title。只有第一次進入時才啟動數位時鐘（`startDigital`）、讀設定顯示首頁表單（`loadHome`），並動態 `import('./clock.js')` 執行 `startClock`。
6. `check()` 進行中再被呼叫（例如連按「立即重試」）直接略過，避免多出一條倒數計時。`tick()` 每秒更新「無法連線到 <網址>，N 秒後重試」，倒數從 10 數到 0 後再呼叫 `check()`，一直循環到連上為止。
7. 送出首頁表單：只送 `{homeURL}`，POST 到 `/api/config`，伺服器以目前設定為底合併。成功 → `location.replace` 到新首頁網址的閘門頁，從步驟 2 重來；失敗 → 在表單下方顯示伺服器回的錯誤。

## 業務規則

- `probe` 的判定：連不上、逾時（`probeClient` 4 秒）、TLS 錯誤、HTTP 5xx → 離線；4xx 代表伺服器活著 → 放行，由網頁自己顯示錯誤。回應本文最多讀 64 KB 後丟棄。
- 探測由 Go 的 HTTP client 發出，不帶 WebView 的 cookie；重新導向照 `net/http` 預設跟隨。
- `/api/probe` 與 `/api/config` 都要求 query 的 `token` 等於本次啟動產生的值，否則回 403（安全邊界見 [ADR 0005](../../docs/adr/0005-local-server-security.md)）；閘門頁收到 403 一樣視為離線，持續重試。
- 首頁表單只在 `/api/config` 讀得到時才顯示；讀不到（token 不對）只留「偏好設定」入口。
- 首頁網址的檢查全部交給伺服器端 `normalizeConfig`（`config.go`）：空白、非 http／https、缺主機名稱、被黑名單或白名單擋下都回錯誤、不存檔。省略 scheme 時補 `https://`，本機與區網位址（`localhost`、`*.local`、迴路與私有 IP）補 `http://`。
- 表單只送 `homeURL`：`/api/config` 是合併語意，這頁開著時從選單切換的置頂、記住的子母畫面大小不會被載入時的舊值蓋掉。
- three.js（`web/vendor/three.module.min.js`）只在離線時載入；載入失敗只記 console，數位時間與日期照常顯示。
- 3D 時鐘配色：`data-theme` 為 `dark`，或不是 `light` 且系統偏好深色 → 深色配色；系統深淺色改變時即時換色。秒針連續掃動，時鐘跟著滑鼠傾斜，滑鼠停 4 秒後改成緩慢擺動。
- 視窗高度 ≤ 360px（子母畫面小視窗）時，隱藏狀態列、按鈕列、首頁表單與訊息，只留時鐘與時間。
- 「偏好設定」按鈕帶 `back=target`，從設定頁返回時再走一次閘門。
- 停在閘門頁、設定頁等本機頁時，「重新載入」（`App.Command` 的 `CmdReload`）改成 `GoHome`，等於再試一次首頁。

## 例外與平台差異

- `App.HandleLoadFailed` 只處理外部 http／https 網址：失敗網址空白、是本機頁、或 `normalizeWebURL` 不通過時不動作；否則以失敗網址載入閘門頁。
- macOS `didFailProvisionalNavigation` 排除 `NSURLErrorCancelled`（-999，被新導覽打斷）與整個 `WebKitErrorDomain`（含換頁政策取消導覽造成的 102），這些不算連不上。只接 provisional 階段的失敗，頁面開始載入之後的失敗不會導回閘門頁。Document PiP 小視窗共用同一個 delegate，它的載入失敗直接略過，不會把主視窗換成閘門頁。
- macOS WebContent 程序被系統終止（`webViewWebContentProcessDidTerminate`）：主視窗直接 `reload`，不經閘門頁；Document PiP 小視窗則直接關閉。
- Windows 沒有接載入失敗事件，`HandleLoadFailed` 不會被呼叫：已經在網站內才斷線時，畫面停在 WebView2 自己的錯誤畫面，不會自動切到離線時鐘；要回首頁才會重新走閘門。
- 閘門頁換到網站的 `location.replace` 在換頁分流裡屬於 `NavOther`，仍會先過網址名單（見 [navigation.md](navigation.md)）。
- 回應超過 4 秒的網站、自簽憑證的內網站台會被判為離線，取捨見 [ADR 0004](../../docs/adr/0004-offline-gate-three-clock.md)。

## 相關設定

| 設定欄位 | 作用 | 預設 |
|---|---|---|
| `homeURL` | 啟動與回首頁時閘門探測的目標；離線頁表單可直接改 | `http://localhost:4546` |
| `pipURL` | 進入子母畫面時改載入的網址，同樣經過閘門；離開時回到進入前的網址 | 空字串（沿用目前頁面） |
| `allowlist`、`blocklist` | 首頁網址存檔時會檢查是否被擋，被擋就不給存 | 空 |
| `theme` | 閘門頁透過 `/theme.js` 標上 `data-theme`，決定時鐘配色 | `auto` |

## 相關程式

| 位置 | 角色 |
|---|---|
| `app.go` 的 `App.GoHome`、`App.NavigateChecked` | 決定外部網址先進閘門頁 |
| `app.go` 的 `App.HandleLoadFailed` | 載入失敗時導回閘門頁 |
| `app.go` 的 `App.Command`（`CmdReload`） | 本機頁上的重新載入改成回首頁 |
| `server.go` 的 `LocalServer.OfflineURL`、`handleProbe`、`probe` | 閘門頁網址、探測 API 與判定 |
| `server.go` 的 `handleConfig` | 首頁表單讀設定、合併寫回首頁網址 |
| `config.go` 的 `normalizeConfig`、`normalizeWebURL` | 首頁網址格式與名單檢查 |
| `web/offline.html` 的 `check`、`tick`、`showOffline`、`loadHome` | 探測、倒數重試、離線畫面、首頁表單 |
| `web/clock.js` 的 `startClock` | three.js 時鐘 |
| `web/settings.html` 的 `gate` | 存檔與返回時進閘門頁 |
| `platform_darwin.m` 的 `didFailProvisionalNavigation`、`webViewWebContentProcessDidTerminate` | macOS 載入失敗與內容程序終止 |
| `platform_darwin.go` 的 `goLoadFailed` | cgo 回呼轉進 `HandleLoadFailed` |
| `platform_windows.go` 的 `platformSetup` | Windows 只綁導覽與名單補查，沒有載入失敗回呼 |
