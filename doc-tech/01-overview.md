---
title: 簡介與技術棧
updated: 2026-11-11
sources:
  - go.mod
  - main.go
  - app.go
  - scripts/build-mac.sh
  - scripts/build-windows.sh
  - scripts/fetch-three.sh
adr:
  - docs/adr/0001-tech-stack.md
  - docs/adr/0015-own-wkwebview-layer.md
  - docs/adr/0007-windows-webview2.md
---

# 簡介與技術棧

## 產品簡介

Localcove 是用 Go 寫的 macOS／Windows 單頁輕量瀏覽器，用途是把「一個常用網址」（預設 `http://localhost:4546`，通常是本機或內網服務）包成獨立 APP：

- 只顯示偏好設定裡的首頁網址；離開該網站的連結交給系統預設瀏覽器。
- 網站連不上時顯示 three.js 離線時鐘，定時重試，恢復後自動回到網站。
- 支援子母畫面（APP 視窗縮成角落的置頂小窗）與網頁的 Document PiP。
- 不自帶瀏覽器引擎，使用系統 WebView，執行檔約 8～12 MB。

目前只發布 macOS（App Store 外的公證版與 Mac App Store 版）；Windows 版維持可交叉編譯，暫不發布、不做實機驗收（見 `docs/tasks.md`）。

## 技術棧

| 層 | 技術 | 說明 |
|---|---|---|
| 主程式 | Go（版本見 `go.mod`） | 模組名 `browserapp`；平台無關的邏輯全在 Go |
| macOS WebView | WKWebView ＋自寫 Objective-C 層 | `platform_darwin.m`（MRC、只用公開 API），經 cgo 由 `platform_darwin.go` 呼叫；最低 macOS 13.0 |
| Windows WebView | Edge WebView2（`github.com/jchv/go-webview2`） | 純 Go、`CGO_ENABLED=0`，可從 macOS 交叉編譯；需 WebView2 Runtime |
| Windows 系統呼叫 | `golang.org/x/sys` | 視窗大小、置頂、DPI、深色標題列 |
| 內建頁面 | HTML／CSS／原生 JS | `web/` 以 `go:embed` 打包，由本機 HTTP 伺服器（綁 `127.0.0.1` 隨機埠、token 保護）提供 |
| 離線時鐘 | three.js 0.170.0 | `web/vendor/`，建置時由 `scripts/fetch-three.sh` 下載並驗 SHA-256，不進版控 |
| 注入腳本 | `docpip.js`、`notify.js`（macOS）、`bridge.js`（Windows） | 補 Document PiP、網頁通知、快捷鍵橋接 |
| 建置與發布 | Bash 腳本、`xcrun notarytool`、App Store Connect API | 見 `scripts/` 與 [建置與散布](business/build-distribution.md)、[Mac App Store 上架](business/app-store.md) |
| 產品官網 | 靜態 HTML（`site/`） | 見 [產品官網](business/website.md) |

## 架構要點

- **單一 `App` 物件＋`View` 介面**：`app.go` 的 `App` 持有設定（`ConfigStore`）、本機伺服器（`LocalServer`）與 `View`；`View` 介面由 `platform_darwin.go` 的 `darwinView` 與 `platform_windows.go` 的 `windowsView` 實作，平台差異靠檔名後綴的 build tag 分開。
- **原生事件回呼 Go 做決策**：macOS 的導覽、載入失敗、選單、通知、結束等事件由 Objective-C 回呼 `go…` 函式，再交給 `App` 的方法判斷；Windows 由 WebView2 事件與 `bridge.js` 送回。
- **所有外部網址先過離線閘門**：啟動、回首頁、存設定、切子母畫面時一律先導到本機的離線頁探測，可連線才 `location.replace` 到目標。
- **UI 操作只在主執行緒**：`main.go` 用 `runtime.LockOSThread` 把 main goroutine 釘在主執行緒；HTTP goroutine 上的回呼經 `View.Dispatch` 丟回主執行緒。
- 目前是單視窗架構；多視窗仍是提議（[ADR 0016](../docs/adr/0016-multi-window.md)）。

## 延伸閱讀

- 決策與取捨：[docs/adr/](../docs/adr/README.md)
- 使用說明與建置指令：[README.md](../README.md)
- 待辦：[docs/tasks.md](../docs/tasks.md)
