---
title: 功能清單（依 use case）
updated: 2026-12-05
sources:
  - README.md
  - app.go
  - config.go
  - web/settings.html
  - web/diagnostics.html
adr: []
---

# 功能清單（依 use case）

依「誰、在什麼情境下用」分類。每列的細節見右欄的業務邏輯文件；平台欄 ✅ 支援、➖ 不支援、⏸ 已實作但未實機驗收。

## A. 瀏覽常用網站（APP 使用者）

| 功能 | 說明 | macOS | Windows | 業務邏輯 |
|---|---|---|---|---|
| 開啟即載入首頁 | 啟動時載入偏好設定的首頁網址 | ✅ | ⏸ | [啟動與載入首頁](business/startup-home.md) |
| 離線時鐘與自動重試 | 首頁連不上時顯示 three.js 時鐘，每 10 秒重試，恢復後自動回網站 | ✅ | ⏸ | [離線閘門與時鐘](business/offline-gate.md) |
| 離線頁直接改首頁網址 | 連不上時可在離線頁改首頁網址，存檔後用新網址重新連線 | ✅ | ⏸ | [離線閘門與時鐘](business/offline-gate.md) |
| 換頁分流 | 跨網站連結、開新視窗交給預設瀏覽器；可改成任何換頁都交出去 | ✅ | ⏸ | [換頁分流](business/navigation.md) |
| 網址白名單／黑名單 | `*`、`**` 比對網域、路徑與參數，命中時顯示封鎖頁 | ✅ | ⏸ | [網址白名單與黑名單](business/url-lists.md) |
| 導覽指令 | 重新載入、回首頁、上一頁／下一頁、在預設瀏覽器開啟目前頁面 | ✅ | ⏸ | [選單、快捷鍵與指令分派](business/menu-commands.md) |
| 網頁通知 | 網站要求通知時 APP 先詢問，允許後轉成系統通知，點通知回到 APP（Windows 交給 WebView2 自行處理） | ✅ | ⏸ | [網頁通知](business/notifications.md) |

## B. 視窗與畫面（APP 使用者）

| 功能 | 說明 | macOS | Windows | 業務邏輯 |
|---|---|---|---|---|
| APP 層級子母畫面 | 視窗縮到右下角並置頂，可拖曳、快捷鍵放大縮小，記住大小 | ✅ | ⏸ | [子母畫面](business/picture-in-picture.md) |
| 子母畫面網址 | 進入子母畫面時改載入另一個網址（例如網站的精簡版） | ✅ | ⏸ | [子母畫面](business/picture-in-picture.md) |
| Document PiP | 網站可開可互動的置頂小視窗（macOS 由 `docpip.js` 補上，Windows 由 WebView2 內建） | ✅ | ⏸ | [子母畫面](business/picture-in-picture.md) |
| 開啟時的視窗 | 預設滿版（保留選單列與 Dock），可改一般視窗 | ✅ | ⏸ | [視窗與外觀](business/window-appearance.md) |
| 視窗置頂 | 偏好設定或「視窗」選單切換 | ✅ | ⏸ | [視窗與外觀](business/window-appearance.md) |
| 深色模式 | 自動、淺色、深色；APP 視窗、內建頁面與網頁 `prefers-color-scheme` 一起切換 | ✅ | ⏸ | [視窗與外觀](business/window-appearance.md) |
| 全螢幕 | 「顯示」選單進入全螢幕 | ✅ | ➖ | [選單、快捷鍵與指令分派](business/menu-commands.md) |

## C. 偏好設定與網站資料（APP 使用者）

| 功能 | 說明 | macOS | Windows | 業務邏輯 |
|---|---|---|---|---|
| 偏好設定頁 | 首頁、換頁政策、子母畫面、視窗、外觀、名單、通知權限；存檔立即套用 | ✅ | ⏸ | [偏好設定](business/settings.md) |
| Cookie 與網站資料保存 | 有期限的 cookie 與 localStorage 重開後保留，session cookie 隨 APP 結束清除 | ✅ | ⏸ | [Cookie 與網站資料](business/website-data.md) |
| 清除網站資料 | 偏好設定一鍵清除 | ✅ | ➖ | [Cookie 與網站資料](business/website-data.md) |
| 內建頁面安全邊界 | 偏好設定、離線頁等內建頁只綁本機、需 token | ✅ | ✅ | [本機頁面伺服器與安全邊界](business/local-server.md) |

## D. 疑難排解（APP 使用者、開發者）

| 功能 | 說明 | 業務邏輯 |
|---|---|---|
| 功能測試頁 | 外部連結、檔案上傳、相機與麥克風、通知、剪貼簿、全螢幕、子母畫面、聲音、儲存空間與環境資訊 | [功能測試頁與開發除錯](business/diagnostics-debug.md) |
| 開發用環境變數 | `BROWSER_APP_URL`、`BROWSER_APP_DEBUG`、`BROWSER_APP_EVAL`、`BROWSER_APP_DRY_EXTERNAL`（後兩者需搭配 `BROWSER_APP_DEBUG=1`） | [功能測試頁與開發除錯](business/diagnostics-debug.md) |

## E. 建置與發布（維護者）

| 功能 | 說明 | 業務邏輯 |
|---|---|---|
| 交付前檢查 | gofmt、兩平台 go vet、單元測試 | [建置與 App Store 外散布](business/build-distribution.md) |
| 建置 | macOS（本機架構或 universal）、Windows（amd64／arm64）、圖示重產 | [建置與 App Store 外散布](business/build-distribution.md) |
| App Store 外散布 | Developer ID 簽章、公證、staple、上架前檢查，輸出 zip 與 DMG；使用者用安裝腳本或 AI 提示詞安裝 | [建置與 App Store 外散布](business/build-distribution.md) |
| Mac App Store 上架 | 憑證與描述檔、打包上傳、上架資料、截圖、沙盒驗收、送審與撤回 | [Mac App Store 上架](business/app-store.md) |
| 產品官網 | 靜態官網、下載頁、隱私權與支援頁的更新、測試與部署 | [產品官網](business/website.md) |

## 規劃中

- 多視窗：每個網址一個獨立視窗，部分設定各自獨立。狀態為提議，尚未實作（[ADR 0016](../docs/adr/0016-multi-window.md)）。
