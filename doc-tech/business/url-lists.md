---
title: 網址白名單與黑名單
updated: 2026-11-12
sources:
  - urlrules.go
  - app.go
  - config.go
  - server.go
  - main.go
  - web/blocked.html
  - web/settings.html
  - bridge.js
  - platform_windows.go
  - platform_darwin.m
adr:
  - docs/adr/0012-url-lists.md
  - docs/adr/0002-navigation-policy.md
---

# 網址白名單與黑名單

限制 APP 能開的網址：黑名單命中一律封鎖；白名單有規則時，只放行名單內的網址。每次導覽在換頁政策之前檢查，載入首頁與設定存檔時也檢查；擋下時改顯示封鎖頁，或依設定交給預設瀏覽器。

## 觸發情境

- 任何經過 `App.HandleNavigation` 的導覽：點連結、開新視窗、重新導向、JS 換頁、macOS 的 iframe。
- `App.NavigateChecked`：啟動、回首頁、子母畫面網址、開發用環境變數 `BROWSER_APP_URL`。
- Windows 每頁開頭 `bridge.js` 呼叫 `__baCheck` → `App.CheckLoaded`。
- 偏好設定存檔（`/api/config` POST → `ConfigStore.Save` → `normalizeConfig`），包含離線頁的首頁表單。
- 啟動時讀設定檔（`loadConfigStore`）。

## 流程

1. `listBlockReason(target, cfg)`：網址解析失敗，或 scheme 不是 http／https → 不檢查，放行。
2. 黑名單由上往下找第一條命中的規則（`firstMatch`）→ 回傳 `blocklist` 與該規則。
3. 白名單至少有一條規則行、且沒有命中 → `allowlistMode` 為 `block` 回 `allowlist`，否則回 `allowlist-external`。
4. 其他情況回空字串，放行。
5. 呼叫端依原因處理（本機頁都跳過）：
   - `HandleNavigation`：見下表，處理完一律取消這次導覽，只有 `NavFrame` 遇到 `allowlist-external` 例外放行。
   - `NavigateChecked`：被擋就直接載入封鎖頁，不分原因，也不經離線閘門。
   - `CheckLoaded`：被擋就呼叫 `showBlocked`，不分原因。
6. 封鎖頁網址由 `LocalServer.BlockedURL(target, reason, rule)` 組成 `blocked.html?token&url&reason&rule`。`showBlocked` 透過 `Dispatch` 丟回主執行緒，等這次導覽取消後才載入。

| 原因 | `NavLink`／`NavNewWindow` | `NavOther` | `NavFrame` |
|---|---|---|---|
| `blocklist` | 封鎖頁 | 封鎖頁 | 取消，不換主視窗 |
| `allowlist-external` | 交給預設瀏覽器 | 封鎖頁 | 放行 |
| `allowlist` | 封鎖頁 | 封鎖頁 | 取消，不換主視窗 |

通過名單後才走換頁政策（見 [navigation.md](navigation.md)）。

## 業務規則

規則語法（`parseURLPattern`）：一行一條 `[scheme://]網域[:埠][/路徑][?參數]`，前後空白忽略，`#` 開頭整行是註解，規則裡 `#` 之後的片段忽略。完整說明見 [ADR 0012](../../docs/adr/0012-url-lists.md)。

- scheme：省略或 `*` 代表 http、https 都可以；寫其他 scheme 報錯。
- 網域：不分大小寫，去掉結尾的「.」；`*` 比對一段（不跨「.」），`**` 跨任意段，開頭的 `**.` 也比對沒有子網域的本身。不可空白，不可含空白、`@`、`\`；IPv6 寫成 `[::1]`。
- 埠：省略或 `*` 代表任何埠，只能寫數字；網址沒寫埠時，http 以 80、https 以 443 比對。
- 路徑：規則與網址都先解碼再比（可直接寫中文）；`*` 不跨「/」，`**` 跨任意層，結尾的 `/**` 也比對不帶這一層的本身。網址路徑空白視為 `/`；省略路徑代表任何路徑，只寫 `/` 只比對首頁（參數不限）。
- 參數：`&` 分隔的 `key` 或 `key=value`，每一條都要在網址找到對應參數，順序不拘，網址多出的參數不影響；只寫 `key` 代表有這個參數就好。key 與 value 都可用 `*`、`**`，兩者都比對任意字元；key 空白報錯。
- 每一部分都是整串比對，不是子字串：`example.com` 不含 `www.example.com`，`*.example.com` 不含 `example.com` 與 `a.b.example.com`，`example.com/**/edit` 不含 `/edit`。
- 黑名單優先於白名單；白名單只有空行或註解等於沒有白名單，不限制。

存檔驗證（`normalizeConfig`）：

- `normalizeURLList` 去掉每行前後空白、丟掉空行、保留註解行；規則解析失敗回「白名單第 N 行「…」：<原因>」或黑名單同格式，N 是設定頁送來的行號（含空行），整份不存。
- 首頁網址、子母畫面網址被名單擋下時不給存：「首頁網址被黑名單「<規則>」擋下」「子母畫面網址不在白名單內」。
- `allowlistMode` 不是 `block` 的值一律改成 `external`。
- 存檔後立即生效（每次判斷都讀 `ConfigStore.Get`），已經開著的頁面不會重新檢查。

封鎖頁（`web/blocked.html`）：

- 顯示被擋的網址；`blocklist` 顯示命中的規則，其他原因顯示「不在白名單內」。
- 「在預設瀏覽器開啟」只在 `allowlist-external` 且網址是 http／https 時出現；它是 `target=_blank` 連結，會以 `NavNewWindow` 再走一次 `HandleNavigation`，交給預設瀏覽器。黑名單與 `block` 模式不提供繞道。
- 「上一頁」只在 `history.length > 1` 時出現；「偏好設定」帶 `back=<被擋網址>`。

## 例外與平台差異

- APP 內建頁面（`LocalServer.IsLocal`）與非 http／https 網址不檢查。
- 只管頁面與 iframe 的導覽，不管圖片、script、fetch、WebSocket 等子資源。
- 啟動讀設定檔時 `normalizeConfig` 失敗（例如手改設定檔留下錯誤規則），整份設定退回預設值，不會報錯；原檔備份成 `config.json.bak`。
- `BROWSER_APP_URL` 不經存檔驗證，被擋時一開 APP 就是封鎖頁。
- macOS：使用者點擊後的伺服器重新導向沿用 `LinkActivated`，在 `external` 模式下會交給預設瀏覽器而不是顯示封鎖頁，一次點擊只外開一次。
- macOS：Document PiP 小視窗的 `NavOther` 視同 `NavFrame`，被擋只取消，不把主視窗換成封鎖頁。
- Windows：點擊與 `window.open` 經 `__baDecide` 走 `HandleNavigation`，規則跟 macOS 相同；表單、重新導向、JS 換頁只能靠頁面開頭的 `__baCheck` 事後補查，內容可能已開始載入，而且不分原因一律顯示封鎖頁。`bridge.js` 只在最上層框架執行，iframe 不在檢查範圍。

## 相關設定

| 設定欄位 | 作用 | 預設 |
|---|---|---|
| `blocklist` | 黑名單，一行一條規則，`#` 開頭為註解 | 空 |
| `allowlist` | 白名單；沒有規則行代表不限制 | 空 |
| `allowlistMode` | 不在白名單的網址：`external` 點擊與開新視窗交給預設瀏覽器、其他顯示封鎖頁；`block` 一律封鎖頁 | `external` |
| `homeURL`、`pipURL` | 存檔時檢查是否被名單擋下，被擋不給存 | `http://localhost:4546`、空字串 |

## 相關程式

| 位置 | 角色 |
|---|---|
| `urlrules.go` 的 `parseURLPattern`、`globRegexp` | 規則語法解析，`*`／`**` 轉正規表示式 |
| `urlrules.go` 的 `urlPattern.match`、`queryCond.matchAny`、`effectivePort` | 單條規則比對 |
| `urlrules.go` 的 `firstMatch`、`listBlockReason` | 名單判斷與擋下原因 |
| `urlrules.go` 的 `normalizeURLList`、`isRuleLine` | 存檔時整理與驗證名單 |
| `config.go` 的 `normalizeConfig`、`loadConfigStore` | 名單驗證、首頁與子母畫面網址檢查、讀檔退回預設 |
| `app.go` 的 `App.HandleNavigation` | 導覽時依原因與種類處理 |
| `app.go` 的 `App.NavigateChecked`、`App.CheckLoaded`、`App.showBlocked` | 載入前、載入後的檢查與顯示封鎖頁 |
| `server.go` 的 `LocalServer.BlockedURL` | 組封鎖頁網址 |
| `web/blocked.html` | 封鎖頁畫面與按鈕 |
| `web/settings.html` | 名單與 `allowlistMode` 的編輯欄位 |
| `bridge.js`、`platform_windows.go` 的 `platformSetup` | Windows 的 `__baCheck` 補查 |
| `platform_darwin.m` 的 `decidePolicyForNavigationAction` | macOS 標出 `NavFrame` 與 Document PiP 的導覽種類 |
| `main.go` 的 `main` | `BROWSER_APP_URL` 直接走 `NavigateChecked` |
