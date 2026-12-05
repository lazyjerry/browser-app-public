# 0007 Windows WebView2 的限制與待驗證事項

- 狀態：已採用（尚未在 Windows 實機驗收）
- 日期：2026-11-03

## 背景

Windows 版用 go-webview2，純 Go、可從 macOS 交叉編譯。但它只開放最基本的 API：沒有 `NavigationStarting`、`NewWindowRequested`、`DownloadStarting` 等事件，也沒有選單。

## 決策

- **導覽政策用注入腳本補**：`bridge.js` 由 `Init` 注入每一頁：
  - 在 `window` 冒泡階段攔連結點擊：先 `preventDefault`，再非同步呼叫 Go 的 `__baDecide`；沒被取消才自己設 `location.href`。
  - 已被網頁 `preventDefault` 的點擊（SPA 站內路由）、`javascript:` 連結、`#` 錨點、`download` 連結不攔。
  - 覆寫 `window.open`（`about:blank` 保留原生行為）。
- **快捷鍵用 keydown 補**：Ctrl+, 偏好設定、Ctrl+Shift+P 子母畫面、Ctrl+Alt+=／- 縮放子母畫面、Ctrl+Shift+O 在預設瀏覽器開啟、Alt+Home 回首頁。
- **浮動視窗用 user32**：`SetWindowPos(HWND_TOPMOST)`、`SystemParametersInfoW(SPI_GETWORKAREA)`、`GetDpiForWindow`。
- WebView2 使用者資料夾指到 `%AppData%\Localcove\WebView2`。

## 後果

- 一般連結、`target=_blank`、`window.open` 的分流行為跟 macOS 一致（邏輯共用 `decideNavigation`）。
- 伺服器重新導向、表單送出本來就不經過 `bridge.js`，自然留在 APP 內。

## 注意事項

- **WebView2 預設把使用者資料放在 exe 旁邊**：裝在 `Program Files` 時沒有寫入權限，WebView 會建立失敗。一定要指定 `DataPath`。
- **沒裝 WebView2 Runtime 時 `NewWithOptions` 回傳 nil**：不是回 error。`newView` 會開啟下載頁並顯示錯誤訊息。Windows 11 內建 Runtime；Windows 10 多半已隨 Edge 安裝，但企業環境可能被移除。
- **`bridge.js` 攔不到的情況**：網頁用 `<form target=_blank>`、`<a>` 在 shadow DOM 裡且 `composed` 事件路徑異常、或網頁自己 `stopPropagation` 的點擊，會照 WebView2 預設行為（開新的 WebView2 視窗或留在原頁）。要完全一致得改用 cgo 版 webview 或直接接 WebView2 COM 的 `NewWindowRequested`。
- **非同步決策有短暫延遲**：點連結後要等 Go 回應才換頁，通常感覺不到。
- **JS binding 是全域的**：外部網站也能呼叫 `__baDecide`、`__baCommand`，見 [0005](0005-local-server-security.md)。
- **影片 PiP、Document PiP 未實測**：WebView2 是 Chromium，影片 PiP 應該可用；Document PiP 在 WebView2 是否開放不確定。測試站沒有 Document PiP 時會退回影片預覽，跟 macOS 補上 Document PiP 之前的行為一樣。Windows 不注入 macOS 的 `docpip.js`，若 WebView2 不支援再評估要不要補（[0003](0003-picture-in-picture.md)）。
- **網頁通知未實測**：WebView2 支援 Notifications API，允許後是否顯示成 Windows 系統通知、go-webview2 會不會處理權限詢問，都要實機確認（[0014](0014-web-notifications.md)）。
- **視窗置頂未實測**：`platformSetOnTop` 用 `SetWindowPos` TOPMOST，子母畫面中只記下設定、離開時才套用（[0013](0013-always-on-top.md)）。
- **尚未在 Windows 實機執行**：只確認交叉編譯與 `go vet` 通過。實機驗收清單見 [tasks.md](../tasks.md)。
- **`debug` 的 `__baClick` 在 Windows 不做事**：合成原生點擊只實作了 macOS。
