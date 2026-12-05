---
title: 選單、快捷鍵與指令分派
updated: 2026-11-12
sources:
  - app.go
  - platform_darwin.m
  - platform_darwin.go
  - bridge.js
  - platform_windows.go
  - debug.go
  - web/settings.html
adr:
  - docs/adr/0003-picture-in-picture.md
  - docs/adr/0005-local-server-security.md
  - docs/adr/0007-windows-webview2.md
  - docs/adr/0008-headless-verification.md
  - docs/adr/0013-always-on-top.md
  - docs/adr/0015-own-wkwebview-layer.md
---

# 選單、快捷鍵與指令分派

使用者從選單或快捷鍵下的指令，最後都以一個整數指令碼送進 `app.go` 的 `App.Command`，在 UI 執行緒上依「目前頁面網址」分派。macOS 由原生選單送出，Windows 沒有選單，由注入每頁的 `bridge.js` 攔鍵盤事件送出。

## 觸發情境

- macOS：點選單項目或按其快捷鍵。
- Windows：在頁面裡按 `bridge.js` 認得的組合鍵。
- debug 模式：頁面呼叫 `__baDebugCommand(n, location.href)`（`debug.go`）。

## 流程

### macOS

1. `platform_darwin.m` 的 `ba_setup` 呼叫 `buildMenu` 建主選單；`addCommand` 建的項目把指令碼存在 `NSMenuItem.tag`，action 指向 `BADelegate` 的 `menuCommand:`。
2. 使用者觸發後，`menuCommand:` 呼叫 cgo 匯出的 `goMenuCommand(tag)`（`platform_darwin.go`）。
3. `goMenuCommand` 以 `currentURL()`（WKWebView 目前網址）當 `current`，呼叫 `theApp.Command`。選單 action 本來就在主執行緒，不必再 `Dispatch`。

### Windows

1. `platformSetup` 綁定 `__baCommand`，並以 `view.Init` 把 `bridge.js` 注入每一頁。
2. `bridge.js` 只在頂層框架執行，在 capture 階段監聽 `keydown`，命中組合鍵時 `preventDefault`、`stopPropagation`，呼叫 `__baCommand(cmd, location.href)`。
3. Go 端收到後以 `view.Dispatch` 丟回主執行緒呼叫 `App.Command`。

### 指令對照

| 碼 | Go 常數 | 選單（macOS） | macOS | Windows | `App.Command` 行為 |
|---|---|---|---|---|---|
| 1 | `CmdPreferences` | APP 名稱 › 偏好設定… | ⌘, | Ctrl+, | 開 `SettingsURL(current)`；目前是內建頁面時 `back` 改用首頁 |
| 2 | `CmdHome` | 顯示 › 回首頁 | ⇧⌘H | Alt+Home | `GoHome` |
| 3 | `CmdReload` | 顯示 › 重新載入 | ⌘R | （F5，WebView2 內建） | 目前是內建頁面 → `GoHome`；否則 `platformReload` |
| 4 | `CmdBack` | 顯示 › 上一頁 | ⌘[ | （Alt+←，WebView2 內建） | `platformBack` |
| 5 | `CmdForward` | 顯示 › 下一頁 | ⌘] | （Alt+→，WebView2 內建） | `platformForward` |
| 6 | `CmdOpenInBrowser` | 顯示 › 在預設瀏覽器開啟目前頁面 | ⇧⌘O | Ctrl+Shift+O | 目前頁面非空、不是內建頁面、`externalAllowed` 通過才 `openExternal` |
| 7 | `CmdTogglePip` | 顯示 › 子母畫面模式 | ⇧⌘P | Ctrl+Shift+P | `TogglePip(current)` |
| 8 | `CmdPipLarger` | 顯示 › 放大子母畫面 | ⌥⌘= | Ctrl+Alt+= | `ScalePip(1.25)` |
| 9 | `CmdPipSmaller` | 顯示 › 縮小子母畫面 | ⌥⌘- | Ctrl+Alt+- | `ScalePip(1/1.25)` |
| 10 | `CmdToggleOnTop` | 視窗 › 視窗置頂 | 無 | 無 | `ToggleOnTop`：反轉並存檔，由 `OnSave` 套用 |

## 業務規則

- **三處數字要一致**：`app.go` 的 `Command` 常數（`iota + 1`，從 1 起算）、`platform_darwin.m` 的 `kCmd*` enum（`kCmdPreferences = 1` 起依序）、`bridge.js` 的 `CMD` 物件。新增或調整順序時三處一起改；`debug.go` 的 `__baDebugCommand` 也直接用同一組數字。
- 未知的指令碼在 `App.Command` 的 `switch` 不命中，什麼都不做。
- 子母畫面放大縮小只在子母畫面模式中有效（`ScalePip` 先檢查 `InPip`）。
- macOS 選單依狀態停用用不到的指令（`BADelegate` 的 `validateMenuItem:`）：放大／縮小子母畫面只在子母畫面中可按；上一頁、下一頁看 WKWebView 的 `canGoBack`、`canGoForward`。
- 「在預設瀏覽器開啟」：`externalAllowed` 放行 http、https、mailto、tel；擋 file、javascript、data、blob、about；其他自訂 scheme 因屬使用者主動操作而放行。
- macOS 的勾選狀態：「子母畫面模式」由 `ba_set_floating` 更新、「視窗置頂」由 `ba_set_on_top` 更新，建選單時依目前置頂狀態設初值。
- macOS 選單另含不經 `App.Command` 的系統項目：關於、隱藏、結束（⌘Q）、「檔案 › 關閉視窗」（⌘W，`performClose:`；關主視窗等於結束 APP，Document PiP 小視窗在前景時只關小視窗）、編輯選單（還原、重做、剪下、拷貝、貼上、全選）、全螢幕（⌃⌘F，`toggleFullScreen:`）、縮到最小、縮放。編輯選單一定要有，否則 WKWebView 收不到 ⌘C／⌘V。
- 設定頁的快捷鍵表（`web/settings.html`）依 `navigator.userAgent` 顯示 macOS 或 Windows 版本，內容要跟上表同步。

## 例外與平台差異

- Windows 沒有選單列，也沒有「視窗置頂」快捷鍵，只能從偏好設定切換。
- Windows 的 `bridge.js` 只送 1、2、6、7、8、9；F5、Alt+←／→ 是 WebView2 預設啟用的瀏覽器快速鍵，直接重新載入或換頁，不經 `App.Command`。因此 Windows 在內建頁面按 F5 只會重新載入該頁，不會像 macOS 改成「回首頁」。
- Windows 的 `platformReload`、`platformBack`、`platformForward` 以 `Eval` 執行 `location.reload()`、`history.back()`、`history.forward()`；macOS 呼叫 WKWebView 的 `reload`、`goBack`、`goForward`。
- Windows 的鍵盤攔截掛在網頁裡：頁面還沒載入 `bridge.js`，或焦點不在 WebView 時，快捷鍵無效。
- `__baCommand` 注入每一頁，外部網站也能呼叫，見 [ADR 0005](../../docs/adr/0005-local-server-security.md) 的注意事項與 [ADR 0007](../../docs/adr/0007-windows-webview2.md)。
- `theApp` 尚未建立時 `goMenuCommand` 直接返回。

## 相關設定

| 設定欄位 | 作用 | 預設 |
|---|---|---|
| `alwaysOnTop` | `CmdToggleOnTop` 反轉並存回的欄位 | `false` |
| `pipURL`、`pipWidth`、`pipHeight` | `CmdTogglePip` 進出子母畫面時讀取 | 空、480、320 |
| `homeURL` | `CmdHome`、內建頁面上 `CmdReload` 的目的地 | `http://localhost:4546` |

## 相關程式

| 位置 | 角色 |
|---|---|
| `app.go` 的 `Command` 常數、`App.Command` | 指令碼定義與分派 |
| `platform_darwin.m` 的 `kCmd*` enum、`buildMenu`、`addCommand`、`menuCommand:`、`validateMenuItem:` | macOS 選單建立、觸發與停用 |
| `platform_darwin.go` 的 `goMenuCommand`、`currentURL` | cgo 回呼進 Go |
| `bridge.js` 的 `CMD`、`keydown` 監聽 | Windows 快捷鍵 |
| `platform_windows.go` 的 `platformSetup`（`__baCommand`）、`platformReload`、`platformBack`、`platformForward` | Windows 指令接收與換頁 |
| `debug.go` 的 `setupDebug`（`__baDebugCommand`） | debug 驗收送指令 |
| `web/settings.html` 的 `keys` | 設定頁顯示的快捷鍵表 |
