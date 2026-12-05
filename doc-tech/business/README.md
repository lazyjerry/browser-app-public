---
title: 業務邏輯索引
updated: 2026-11-11
sources: []
adr: []
---

# 業務邏輯索引

一個 use case 一份，章節固定為：觸發情境、流程、業務規則、例外與平台差異、相關設定、相關程式。新增 use case 時依 [docs/templates/doc-tech-business.md](../../docs/templates/doc-tech-business.md) 建檔，並在下表與 [02-features.md](../02-features.md) 加一列。

## 瀏覽

| 文件 | 摘要 |
|---|---|
| [啟動與載入首頁](startup-home.md) | `main` 的啟動順序、`BROWSER_APP_URL` 覆寫，首頁經名單與離線閘門載入 |
| [離線閘門與時鐘](offline-gate.md) | 外部網址先探測，連不上顯示時鐘、每 10 秒重試，可直接改首頁 |
| [換頁分流](navigation.md) | 先查名單，再依換頁政策決定留在 APP 或交給預設瀏覽器 |
| [網址白名單與黑名單](url-lists.md) | 規則語法、黑名單優先、各導覽種類的處理、存檔驗證與封鎖頁 |
| [網頁通知](notifications.md) | `notify.js` 橋接、兩段授權、發送與點擊通知；Windows 不經 APP |

## 視窗與畫面

| 文件 | 摘要 |
|---|---|
| [子母畫面](picture-in-picture.md) | APP 層級浮動視窗的進出、縮放、記住大小，加上 macOS Document PiP 補丁 |
| [視窗與外觀](window-appearance.md) | 開啟時滿版或一般視窗、視窗置頂、深色模式在兩平台與內建頁面的套用 |
| [選單、快捷鍵與指令分派](menu-commands.md) | 指令編號對照、三處數字一致的規則、Windows 快捷鍵差異 |

## 設定與資料

| 文件 | 摘要 |
|---|---|
| [偏好設定](settings.md) | 設定欄位、正規化規則、原子存檔，存檔後哪些立即生效、哪些下次生效 |
| [Cookie 與網站資料](website-data.md) | 有期限與 session cookie 的保存規則、資料位置、macOS 清除流程 |
| [本機頁面伺服器與安全邊界](local-server.md) | 只聽本機隨機埠、token 與 Host 檢查、各 API 與內建頁面網址 |

## 疑難排解

| 文件 | 摘要 |
|---|---|
| [功能測試頁與開發除錯](diagnostics-debug.md) | 測試頁各項目、debug 環境變數與 `__ba*` 掛鉤、無頭驗收 |

## 建置與發布

| 文件 | 摘要 |
|---|---|
| [建置與 App Store 外散布](build-distribution.md) | 檢查、兩平台建置、圖示、本機安裝、preflight 與 Developer ID 公證 |
| [Mac App Store 上架](app-store.md) | 簽章素材、打包上傳、上架資料、截圖、沙盒驗收、送審與撤回 |
| [產品官網](website.md) | 用腳本重產 `site/`、本機 Playwright 驗證、部署到 Cloudflare Pages |
