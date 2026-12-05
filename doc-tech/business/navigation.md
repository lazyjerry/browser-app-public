---
title: 換頁分流
updated: 2026-11-12
sources:
  - navigation.go
  - app.go
  - config.go
  - platform_darwin.m
  - platform_darwin.go
  - platform_windows.go
  - bridge.js
  - web/settings.html
adr:
  - docs/adr/0002-navigation-policy.md
  - docs/adr/0003-picture-in-picture.md
  - docs/adr/0007-windows-webview2.md
  - docs/adr/0012-url-lists.md
---

# 換頁分流

單頁瀏覽器的核心規則：每一次導覽決定留在 APP 內、交給系統預設瀏覽器，或改顯示封鎖頁。由使用者點連結、開新視窗、網頁重新導向或 JS 換頁觸發；兩平台各自攔截後，共用 `App.HandleNavigation` 與 `decideNavigation` 判斷。

## 觸發情境

- 使用者點連結，含按住 ⌘（macOS）或 Ctrl／Shift／Meta（Windows）點擊、`target=_blank`。
- 網頁呼叫 `window.open`。
- 表單送出、伺服器重新導向、JS 改 `location`、上一頁／下一頁。
- iframe 內的導覽（僅 macOS 攔得到）。
- 使用者按「在預設瀏覽器開啟目前頁面」（⇧⌘O／Ctrl+Shift+O）。
- macOS 主視窗的主框架收到 WebKit 無法顯示的回應（附件下載）。

## 流程

1. 平台層判斷導覽種類 `NavKind`：
   - macOS `BADelegate` 的 `decidePolicyForNavigationAction`：`targetFrame == nil` → `NavNewWindow`；非主框架 → `NavFrame`；主框架且 `navigationType` 為 `LinkActivated` → `NavLink`，否則 `NavOther`。`NavLink` 帶 ⌘ 改成 `NavNewWindow`；Document PiP 小視窗的 `NavOther` 改成 `NavFrame`。
   - macOS `createWebViewWithConfiguration`（`window.open`、`target=_blank`）：Document PiP 標記網址交給 `openDocPip`；空網址與 `about:blank` 不處理；其餘以 `NavNewWindow` 問 Go。一律回傳 nil，不建立新 WebView。
   - Windows `bridge.js`（只在最上層框架執行）：攔 click 與 `window.open`，以 `__baDecide(href, location.href, kind)` 非同步問 Go。
2. macOS 的 `goDecideNavigation`、Windows 在 `platformSetup` 綁定的 `__baDecide` 都呼叫 `App.HandleNavigation(target, current, kind)`，回傳 true 代表取消這次導覽。
3. `HandleNavigation` 先對非本機頁跑 `listBlockReason`，命中就依名單規則處理並取消（見 [url-lists.md](url-lists.md)）。
4. `NavFrame` 通過名單後直接放行，不套換頁政策。
5. 其餘交給 `decideNavigation(target, current, kind, cfg.NavPolicy, srv.origin)`：結果 `NavAllow` → 不取消；`NavExternal` → 先過 `externalAllowed(target, kind != NavOther)`，允許才呼叫 `openExternal`，不論有沒有開出去都取消這次導覽。
6. `openExternal`：`BROWSER_APP_DRY_EXTERNAL=1`（`dryExternal`）時只記 log；否則呼叫 `platformOpenExternal`，macOS 用 `NSWorkspace openURL:`，Windows 用 `ShellExecute`。

## 業務規則

`decideNavigation` 依序判斷，先符合的先決定：

- 網址解析失敗 → 留在 APP。
- scheme 不是 http、https、about、data、blob → 交給系統（例如 `mailto:`、`tel:`、`vscode:`）。
- about、data、blob → 留在 APP。
- 目標是 APP 內建頁面（本機伺服器的 origin）→ 留在 APP。
- `NavNewWindow` → 一律交給系統。
- `NavLink`：
  - 目前網址解析失敗、沒有 scheme（第一次載入），或目前停在內建頁面 → 留在 APP。
  - 跟目前網址只差 `#fragment`（`sameDocument`）→ 留在 APP。
  - 政策為 `all`，或目標與目前頁面的 origin（scheme＋host 含埠，不分大小寫）不同 → 交給系統。
  - 其餘 → 留在 APP。
- `NavOther`（表單、重新導向、JS 換頁、上一頁）→ 留在 APP。

`externalAllowed` 決定能不能真的交給系統：

- http、https、mailto、tel → 允許。
- file、javascript、data、blob、about → 一律拒絕。
- 其他自訂 scheme → 只有使用者發起（`kind != NavOther`）才允許；網頁自動跳轉到自訂 scheme 會被取消，也不開啟。

「在預設瀏覽器開啟目前頁面」（`App.Command` 的 `CmdOpenInBrowser`）：目前網址非空、不是內建頁面，且 `externalAllowed(current, true)` 通過才開。

## 例外與平台差異

- macOS 在 `ba_setup` 設 `javaScriptCanOpenWindowsAutomatically = NO`，沒有使用者手勢的 `window.open` 不會走到 `createWebViewWithConfiguration`。
- Windows `bridge.js` 改寫 `window.open`：非 `about:blank` 的呼叫一律以 `NavNewWindow` 交給 Go，不分有沒有手勢，等同使用者發起；`about:blank` 交還原生 `window.open`。
- Windows 的 click 攔截只處理左鍵、沒被 `preventDefault`（SPA 已自行處理的不攔）、沒按 Alt 的點擊；略過 `download` 連結、`javascript:` 與 `#` 開頭的 href。`target` 不是 `_self`／`_top`／`_parent`，或按住 Ctrl／Shift／Meta 視為新視窗。Go 回答不取消時，由腳本自己 `location.href = href`。
- Windows 攔不到表單、重新導向、JS 換頁與 iframe，這些不經 `HandleNavigation`，只有頁面開頭的名單補查 `App.CheckLoaded`（限制見 [ADR 0007](../../docs/adr/0007-windows-webview2.md)）。
- macOS 點擊後的伺服器重新導向沿用 `LinkActivated`，仍算 `NavLink`。
- macOS 取消導覽後 `didFailProvisionalNavigation` 會收到 `WebKitErrorDomain` 錯誤，已排除，不會誤顯示離線頁（見 [offline-gate.md](offline-gate.md)）。
- macOS `decidePolicyForNavigationResponse`：`canShowMIMEType` 為 NO（附件下載、zip 等）時一律取消；只有主視窗的主框架（`forMainFrame` 且是 `gWebView`）的 http／https 網址才由 Objective-C 層的 `openExternal` 交給預設瀏覽器，iframe 與 Document PiP 小視窗裡的下載直接丟棄，網頁不能不經點擊就叫出預設瀏覽器；這條不經 Go，`BROWSER_APP_DRY_EXTERNAL` 不生效。Windows 沒有對應攔截。
- Document PiP 小視窗（[ADR 0003](../../docs/adr/0003-picture-in-picture.md)）是原頁的一部分：自己的 `NavOther` 視同 `NavFrame`，只套名單，被擋下時只取消，不會把主視窗換成封鎖頁。
- 規則取捨（為什麼重新導向留在 APP、iframe 不套政策）見 [ADR 0002](../../docs/adr/0002-navigation-policy.md)。

## 相關設定

| 設定欄位 | 作用 | 預設 |
|---|---|---|
| `navPolicy` | `cross-origin`：跨網站的點擊才交出去；`all`：任何點連結換頁都交出去。其他值存檔時改回 `cross-origin` | `cross-origin` |
| `allowlist`、`blocklist`、`allowlistMode` | 在換頁政策之前先套用，見 [url-lists.md](url-lists.md) | 空、空、`external` |

## 相關程式

| 位置 | 角色 |
|---|---|
| `navigation.go` 的 `NavKind`、`NavDecision`、`decideNavigation` | 導覽種類與換頁政策判斷 |
| `navigation.go` 的 `sameDocument`、`originOf` | 頁內錨點與同源判斷 |
| `navigation.go` 的 `externalAllowed` | 限制能交給系統的 scheme |
| `app.go` 的 `App.HandleNavigation` | 名單 → iframe → 換頁政策的總入口 |
| `app.go` 的 `openExternal`、`dryExternal` | 交給預設瀏覽器，debug 時只記錄 |
| `app.go` 的 `App.Command`（`CmdOpenInBrowser`） | 目前頁面交給預設瀏覽器 |
| `config.go` 的 `NavPolicyAll`、`NavPolicyCrossOrigin`、`normalizeConfig` | 換頁政策欄位與預設值 |
| `platform_darwin.m` 的 `decidePolicyForNavigationAction`、`createWebViewWithConfiguration`、`decidePolicyForNavigationResponse`、`ba_setup` | macOS 攔截導覽、新視窗與下載 |
| `platform_darwin.go` 的 `goDecideNavigation` | cgo 回呼轉進 `HandleNavigation` |
| `platform_windows.go` 的 `platformSetup`、`platformOpenExternal` | Windows 綁定 `__baDecide` 與開外部網址 |
| `bridge.js` | Windows 攔 click 與 `window.open` |
| `web/settings.html` | 偏好設定的換頁政策選項 |
