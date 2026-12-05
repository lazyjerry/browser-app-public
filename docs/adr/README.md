# 架構決策紀錄（ADR）

每份 ADR 記一個決策：當時的背景、選了什麼、帶來什麼後果。踩過的坑寫在各份的「注意事項」，改動相關程式前先讀。

狀態用語：**已採用**（照這份做）、**已取代**（被另一份取代，文中註明）、**提議**（尚未定案）。

| 編號 | 標題 | 狀態 |
|------|------|------|
| [0001](0001-tech-stack.md) | 技術選型：Go + webview_go（macOS）＋ go-webview2（Windows） | 已採用（macOS 的 webview_go 由 0015 取代） |
| [0002](0002-navigation-policy.md) | 換頁與多頁面交給預設瀏覽器的導覽政策 | 已採用 |
| [0003](0003-picture-in-picture.md) | 子母畫面：APP 層級浮動視窗 ＋ Document PiP（網頁影片 PiP 已移除） | 已採用 |
| [0004](0004-offline-gate-three-clock.md) | 離線閘門頁與內嵌 three.js 時鐘 | 已採用 |
| [0005](0005-local-server-security.md) | 本機 HTTP 伺服器的安全邊界 | 已採用 |
| [0006](0006-app-store-feasibility.md) | Apple App Store 上架可行性 | 已採用 |
| [0007](0007-windows-webview2.md) | Windows WebView2 的限制與待驗證事項 | 已採用 |
| [0008](0008-headless-verification.md) | 沒有螢幕權限時的自動驗收方式 | 已採用 |
| [0009](0009-startup-window.md) | 開啟時預設滿版視窗 | 已採用 |
| [0010](0010-dark-mode.md) | 深色模式 | 已採用 |
| [0011](0011-cookies-website-data.md) | Cookie 與網站資料的保存 | 已採用 |
| [0012](0012-url-lists.md) | 網址白名單與黑名單 | 已採用 |
| [0013](0013-always-on-top.md) | 視窗置頂 | 已採用 |
| [0014](0014-web-notifications.md) | 網頁通知 | 已採用（macOS 橋接） |
| [0015](0015-own-wkwebview-layer.md) | macOS 自建 WKWebView 層，取代 webview_go | 已採用 |
| [0016](0016-multi-window.md) | 多視窗：每個網址一個獨立視窗 | 提議 |

新增 ADR：複製任一份的章節結構（狀態、日期、背景、決策、後果、注意事項），編號接續，並在上表加一列。
