# 0006 Apple App Store 上架可行性

- 狀態：已採用（Developer ID＋公證已完成；決定上架 Mac App Store，MAS 建置進行中）
- 日期：2026-11-03

## 背景

評估這個 APP 能不能上架 Mac App Store（MAS），以及不上架時怎麼散布。

## 評估

### 技術面：現況不能直接上架，改造後可行

| 項目 | 現況 | 上架要做的事 |
|------|------|--------------|
| 私有 API | 已全部移除：自建 WKWebView 層取代 webview_go（[0015](0015-own-wkwebview-layer.md)），影片 PiP 的私有設定也已移除（[0003](0003-picture-in-picture.md)） | 送審前用 `strings` 掃執行檔確認 |
| App Sandbox | 已開（[0015](0015-own-wkwebview-layer.md)，Developer ID 版也套用） | `packaging/entitlements.plist`：app-sandbox、network.client、network.server（本機伺服器）、files.user-selected.read-only（網頁上傳檔案）、相機與麥克風（視訊網站） |
| 設定檔位置 | `os.UserConfigDir()` | 沙盒內會自動對應到容器目錄，不用改 |
| 開啟預設瀏覽器 | `NSWorkspace openURL` | 沙盒允許，不用改 |
| ATS | `NSAllowsArbitraryLoadsInWebContent` | 允許，但審查時要說明為什麼需要載入 http 網站 |
| 簽章 | Developer ID＋公證（`scripts/notarize-mac.sh`） | Mac App Distribution 與 Mac Installer Distribution 憑證、provisioning profile，經 App Store Connect 上傳（Apple Developer Program 已加入） |
| 執行檔 | Go＋cgo | 可以上架，但要 universal binary（`scripts/build-mac.sh --universal`）與正確的 Info.plist |

### 審查面：主要風險是 4.2「最低功能」

- App Review Guideline 4.2：只把網站包成 APP、沒有額外原生價值的，常被以「Minimum Functionality」退件。
- 這個 APP 是「使用者自己設定網址」的通用瀏覽器，原生價值在子母畫面、離線時鐘、外部連結分流，有機會通過，但要在審查說明與截圖裡講清楚，風險中到高。
- 2.5.6：iOS 要求網頁瀏覽一律用 WebKit；macOS 沒有這項限制，用 WKWebView 本來就符合。
- 隱私：要填 App Privacy 問卷（APP 本身不收集資料，但網頁內容由使用者決定），並提供隱私權政策網址。

## 決策

1. **短期：Developer ID 簽章＋公證（notarization）在 App Store 外散布**。已完成：`scripts/notarize-mac.sh` 一步完成簽章、公證與 staple，憑證設定見 `scripts/setup-notarization.sh`。
2. **上架 MAS 與 Developer ID 用同一個建置**（[0015](0015-own-wkwebview-layer.md)）：私有 API 已移除、沙盒已開；接著改用 Mac App Distribution 憑證，先送 TestFlight for Mac 驗證沙盒下上傳檔案、相機與麥克風、通知正常，再送審。
3. Windows 可考慮 Microsoft Store（MSIX 封裝），WebView2 網頁包裝類 APP 在 Microsoft Store 的審查較寬鬆，但本專案尚未評估細節。

## 注意事項

- **私有 API 掃描不只看自己的程式**：webview_go 這種第三方函式庫用的 KVC 一樣會被抓，也一樣算在你頭上。
- **沙盒下 `network.server` 少了就整個白畫面**：本機伺服器是設定頁與離線頁的基礎。
- **hardened runtime 也要相機／麥克風 entitlement**：Developer ID 版即使不開沙盒，開 hardened runtime 後網頁要求相機或麥克風仍需要 `packaging/entitlements.plist` 的兩個 key，加上 Info.plist 的用途說明，否則系統直接拒絕或終止程序。
- **公證需要 Apple ID 的 App 專用密碼或 API key**：不要把憑證寫進腳本或版控，用 `notarytool store-credentials` 存到鑰匙圈。

上架前要補的缺口、審查風險與送審素材，整理在 [上架評估](../app-store-evaluation.md)。
