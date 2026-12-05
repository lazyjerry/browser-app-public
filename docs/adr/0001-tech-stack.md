# 0001 技術選型：Go + webview_go（macOS）＋ go-webview2（Windows）

- 狀態：已採用（macOS 的 webview_go 已由 [0015](0015-own-wkwebview-layer.md) 的自建 WKWebView 層取代；以下 webview_go 相關內容僅供歷史參考）
- 日期：2026-11-03

## 背景

需求是用 Go 做一個 macOS 與 Windows 都能跑的輕量單頁瀏覽器。不能自帶瀏覽器引擎（Electron／CEF 動輒上百 MB），要用系統內建的 WebView：macOS 的 WKWebView、Windows 的 Edge WebView2。

## 決策

- macOS 用 `github.com/webview/webview_go`（cgo，包 WKWebView），外加自己寫的 Objective-C 層 `platform_darwin.m` 補齊它沒有的功能。
- Windows 用 `github.com/jchv/go-webview2`（純 Go，不需要 cgo），可以從 macOS 交叉編譯。
- 兩邊用 `app.go` 的 `View` 介面統一；平台差異放在 `platform_darwin.*`、`platform_windows.go`，靠檔名後綴的 build tag 分開。
- 共用邏輯（導覽判斷、設定、本機伺服器、離線頁）全部是平台無關的 Go 或內嵌網頁。

## 後果

- macOS 版需要 Xcode Command Line Tools（cgo）；Windows 版 `CGO_ENABLED=0` 就能編。
- 執行檔約 8～12 MB，啟動快，記憶體跟著系統 WebView 走。
- webview_go 只提供「一個視窗＋一個 WebView」，選單、導覽政策、新視窗、檔案選擇、JS 對話框、浮動視窗都要自己補，這部分在 `platform_darwin.m`。

## 注意事項

- **webview_go 沒有選單**：沒有「編輯」選單時 ⌘C／⌘V／⌘A 全部失效。`platform_darwin.m` 的 `buildMenu` 補了 App／編輯／顯示／視窗四個選單，拿掉會壞。
- **webview_go 的 UIDelegate 會被釋放**：它設的 UI delegate 是 autorelease 物件，而 WKWebView 的 delegate 是 weak，檔案上傳面板、`alert()` 會隨機失效。`ba_setup` 換成自己的 `BADelegate`，由全域變數 `gDelegate` 持有。之後若改動 delegate，一定要有強參照。
- **webview_go 動用私有 API**：它用 KVC 設定 WKPreferences 的 `fullScreenEnabled`、`javaScriptCanAccessClipboard`、`DOMPasteAllowed`（debug 時還有 `developerExtrasEnabled`）。這些不是公開 API，影響 Mac App Store 上架，見 [0006](0006-app-store-feasibility.md)。已隨 webview_go 一起移除（[0015](0015-own-wkwebview-layer.md)）。
- **`platform_darwin.m` 是 MRC（手動 retain/release）**：cgo 預設不開 ARC，新增物件要自己 `retain`／`release`／`autorelease`。
- **webview_go 編譯時會印 `-Wdeprecated-literal-operator` 警告**：來自它的 C++ 標頭，屬上游問題，不影響結果。移除 webview_go 後已沒有這個警告，腳本也不再過濾。
- **選單 tag 與 Go 的 `Command` 常數要一致**：`app.go` 的 `CmdPreferences`…`CmdPipSmaller` 與 `platform_darwin.m` 的 `kCmd…` enum、`bridge.js` 的 `CMD` 是同一組數字，新增指令三處都要改。
- **專案放在 Dropbox 等雲端同步資料夾時**：雲端只保留線上副本的檔案在編譯時可能讀不到或很慢；`dist/` 也會被同步。要穩定編譯可以把專案設為「離線可用」。
