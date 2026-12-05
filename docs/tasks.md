# 任務清單

最後更新：2026-12-05

狀態：✅ 完成並驗收　🟡 完成但未實機驗收　⬜ 未開始　⏸ 暫緩

第一版送審時是 1.0.0，等待審查期間撤回，改以 1.1.0（建置 3，加入離線頁直接改首頁網址）重新送審（2026-11-07）。到 1.0.0 送審為止完成的需求、實作項目與上架流程封存在 [archive/tasks-1.0.0.md](archive/tasks-1.0.0.md)；本檔只追蹤還沒做完的事。

目前只發布 macOS，驗收以 macOS 為主；Windows 暫不發布、不做實機測試，相關待辦移到「暫緩：Windows」。

## 待辦

- ⬜ 在另一台 Mac 下載公證後的 zip，確認不跳安全警告、能直接開啟（本機已模擬下載的隔離標記，Gatekeeper 判定 Notarized Developer ID）
- ⬜ 人工檢視離線時鐘的外觀與深淺色模式
- ⬜ 人工按一次 Document PiP 小視窗的關閉鈕，確認網頁收到 `pagehide`（自動測試點不到）
- ⬜ 人工驗收 macOS 網頁通知：按「允許」與系統詢問、通知出現在通知中心、點通知回到 APP（自動測試按不到 sheet，[ADR 0014](adr/0014-web-notifications.md)）
- ✅ 重新公證發布：1.2.0（建置 4）以 `scripts/notarize-mac.sh` 重出 zip 與 DMG，模擬下載後 Gatekeeper 判定 Notarized Developer ID（2026-12-05）
- ⬜ 人工驗收自建 WKWebView 層：按紅色關閉鈕結束時會記住子母畫面大小、網頁影片全螢幕鈕、AI 頁面的「複製」按鈕（`navigator.clipboard`）（[ADR 0015](adr/0015-own-wkwebview-layer.md)）
- ⬜ 2026-11-13 18:00 檢查 1.1.0 是否已在 Mac App Store 上架（審查狀態、商店頁面能否搜尋到）

## 暫緩：Windows

目前不發布 Windows，以下實機驗收等決定發布再做；程式碼維持能交叉編譯即可。

- ⏸ Windows 實機驗收：
  - 啟動與缺 WebView2 Runtime 的提示
  - 連結分流、`window.open`
  - 子母畫面切換、放大縮小與最大化還原
  - 影片 PiP、Document PiP 是否可用
  - 高 DPI 縮放
- ⏸ Windows 實機驗收深色標題列與名單補查
- ⏸ Windows 實機驗收視窗置頂，以及網頁通知會不會變成系統通知
- ⏸ Windows 在子母畫面中直接結束時記住大小、清除網站資料（go-webview2 沒有包 ClearBrowsingData）

## 多視窗（提議）

每個網址一個獨立視窗、部分設定每視窗分開。範圍與做法見 [ADR 0016](adr/0016-multi-window.md)，確認後再開工。

- ⬜ 決定範圍：哪些設定每視窗分開（提議：首頁、換頁政策、名單、子母畫面網址與大小、置頂、開啟時滿版）；網站資料第一版共用
- ⬜ 階段 1：`Config` 加 `Windows []WindowProfile`、舊設定自動遷移成 `main`、`ConfigStore.Update`，單元測試
- ⬜ 階段 2：原生層 `BAWindow` 登錄表、C 介面與 cgo 回呼帶 `wid`，仍只開一個視窗；跑現有驗收腳本確認行為不變
- ⬜ 階段 3：開多個視窗、「開啟視窗」選單、選單作用於前景視窗、最後一個視窗關閉才結束、每視窗記住位置
- ⬜ 階段 4：設定頁「通用」＋視窗頁籤，新增、刪除、改名，返回與儲存後回到該視窗
- ⬜ 通知帶 `wid`：識別碼不互蓋、點通知回到發出的視窗
- ⬜ 更新 App Store 描述與截圖、行銷頁
- ⏸ 每視窗獨立登入（`dataStoreForIdentifier:` 要 macOS 14），等確定有需求再決定
