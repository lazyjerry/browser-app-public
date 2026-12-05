---
title: 視窗與外觀
updated: 2026-11-12
sources:
  - main.go
  - app.go
  - config.go
  - server.go
  - platform_darwin.go
  - platform_darwin.m
  - platform_windows.go
  - bridge.js
  - web/settings.html
  - web/app.css
  - web/clock.js
  - web/offline.html
  - web/blocked.html
  - web/diagnostics.html
adr:
  - docs/adr/0009-startup-window.md
  - docs/adr/0010-dark-mode.md
  - docs/adr/0013-always-on-top.md
---

# 視窗與外觀

管三件事：APP 開啟時視窗是滿版還是一般大小、視窗要不要浮在其他 APP 上、外觀是淺色、深色還是跟隨系統。三者都存在偏好設定；開啟時視窗只在啟動時套用，置頂與外觀在存檔後立即套用。

## 觸發情境

- APP 啟動：`main` 依序呼叫 `platformSetup`、`platformStartupWindow`、`platformApplyTheme`、`platformSetOnTop`。
- 偏好設定存檔：`ConfigStore.Save` 成功後的 `OnSave` 回呼。
- macOS 選單「視窗 › 視窗置頂」→ `App.Command` 的 `CmdToggleOnTop` → `App.ToggleOnTop`。
- 設定頁點選外觀選項（只預覽）。

## 流程

**開啟時的視窗**

1. `main` 以 `StartupWindow == maximized` 呼叫 `platformStartupWindow`，此時視窗尚未顯示。
2. macOS `ba_startup_window`：滿版就把視窗設成所在螢幕的 `visibleFrame`（保留選單列與 Dock），不開自動儲存；一般視窗就 `setFrameUsingName` 還原上次的位置與大小，再開啟 `frameAutosaveName`，沒存過就維持 `ba_create` 置中的 1200×800。
3. Windows：滿版用 `ShowWindow(SW_MAXIMIZE)`；一般視窗不做事，維持建立時置中的 1200×800。
4. `ba_run`（macOS）套用完才 `makeKeyAndOrderFront`，避免先閃一下預設大小。

**視窗置頂**

1. `ToggleOnTop` 把 `AlwaysOnTop` 反轉後 `Save`；存檔失敗只寫 log。設定頁勾選並儲存也走同一個 `Save`。
2. `OnSave` 把套用丟回主執行緒呼叫 `platformSetOnTop`。
3. macOS `ba_set_on_top`：更新選單打勾；不在子母畫面就把視窗層級設成 `NSFloatingWindowLevel` 或 `NSNormalWindowLevel`，在子母畫面中只改 `gSavedLevel`。
4. Windows `platformSetOnTop`：記下 `onTop`；不在子母畫面就 `SetWindowPos` 設 `HWND_TOPMOST`／`HWND_NOTOPMOST`，不動位置、不搶焦點。

**深色模式**

1. `OnSave` 或啟動時呼叫 `platformApplyTheme(theme)`。
2. macOS `ba_set_appearance`：`auto` 把 `NSApp.appearance` 設回 nil 跟隨系統，`light` 設 Aqua，`dark` 設 DarkAqua。WKWebView 跟著 APP 外觀，外部網頁收到的 `prefers-color-scheme` 一起變，網站有寫深色樣式才會換色。
3. Windows `platformApplyTheme`：只改標題列，`DwmSetWindowAttribute(DWMWA_USE_IMMERSIVE_DARK_MODE)`；`dark` 開、`light` 關，`auto` 以 `systemPrefersDark` 讀登錄檔 `AppsUseLightTheme` 是否為 0。
4. 內建頁面（設定、離線、封鎖、功能測試）在 `<head>` 同步載入 `/theme.js`；`handleTheme` 回一行 JS 把 `document.documentElement.dataset.theme` 設成目前的外觀值。
5. `web/app.css` 依 `data-theme` 決定色票：`dark` 強制深色；`light` 強制淺色；`auto` 由 `@media (prefers-color-scheme: dark)` 決定。離線時鐘 `clock.js` 的材質顏色用同一套判斷，並在系統深淺色變動時重套。
6. 設定頁改外觀選項時只改本頁的 `data-theme` 預覽；按儲存後才套用到 APP 視窗，接著導回離線閘門頁重新載入。

## 業務規則

- `startupWindow` 不是 `normal` 就視為 `maximized`；舊設定檔沒有這欄時一律滿版。改這項要下次開啟 APP 才生效。
- 「滿版」不是原生全螢幕；原生全螢幕只能用 macOS ⌃⌘F 手動切換，全螢幕中不能切換子母畫面。
- `theme` 不是 `light` 或 `dark` 就視為 `auto`。
- `/theme.js` 不檢查 token，外觀不是機密（[ADR 0010](../../docs/adr/0010-dark-mode.md)）。
- 任何一次 `Save`（包含子母畫面記住大小、通知權限）都會觸發 `OnSave`，重新套用外觀、置頂與通知名單。
- 一般置頂不加 `CanJoinAllSpaces`，不會跟著切換桌面空間，也蓋不過其他 APP 的原生全螢幕；跟所有空間走的只有子母畫面。
- 子母畫面中切換置頂不改當下層級，離開子母畫面時依當時的設定還原（見 [子母畫面](picture-in-picture.md)）。
- 設定頁與離線頁只送使用者改過的欄位，`/api/config` 以目前設定為底合併：頁面開著時從選單切換置頂，再按儲存不會被蓋掉（除非使用者在頁面上也動了置頂勾選）。

## 例外與平台差異

- macOS 的視窗位置只在一般視窗模式自動儲存；在子母畫面中結束 APP 時，`appWillTerminate` 先把視窗還原成 `gSavedFrame`，只有開著 `frameAutosaveName`（一般視窗模式）才 `saveFrameUsingName`，滿版模式不會把滿版大小存成「上次的一般大小」。
- Windows 的外部網頁不受 APP 外觀影響，`prefers-color-scheme` 跟著 Windows 系統設定；只有標題列與內建頁面照偏好設定。
- Windows `auto` 只在套用當下讀一次登錄檔，系統切換深淺色後要等下次存檔或重開 APP 標題列才會跟上。
- Windows 沒有原生選單，`bridge.js` 也沒有對應快捷鍵，視窗置頂只能從設定頁切換。
- Windows 取不到視窗 handle 或系統沒有 `DwmSetWindowAttribute` 時，標題列不處理。
- Windows 的滿版、置頂與標題列切換尚未在實機驗證。

## 相關設定

| 設定欄位 | 作用 | 預設 |
|---|---|---|
| `startupWindow` | `maximized` 滿版、`normal` 一般視窗；下次開啟生效 | `maximized` |
| `alwaysOnTop` | 視窗浮在其他 APP 的視窗上；存檔後立即生效 | false |
| `theme` | `auto`、`light`、`dark`；存檔後立即生效 | `auto` |

## 相關程式

| 位置 | 角色 |
|---|---|
| `main.go` `main` | 啟動時套用三項設定、註冊 `OnSave` |
| `app.go` `ToggleOnTop` | 選單切換置頂並存檔 |
| `config.go` `normalizeConfig` | `startupWindow`、`theme` 的預設值與正規化 |
| `server.go` `handleTheme` | 提供 `/theme.js` |
| `platform_darwin.go` `platformStartupWindow`、`platformSetOnTop`、`platformApplyTheme` | 轉呼叫 macOS 原生層 |
| `platform_darwin.m` `ba_startup_window`、`ba_set_on_top`、`ba_set_appearance`、`buildMenu` | macOS 視窗大小、層級、外觀與「視窗置頂」選單 |
| `platform_windows.go` `platformStartupWindow`、`platformSetOnTop`、`platformApplyTheme`、`systemPrefersDark` | Windows 最大化、topmost 與標題列 |
| `web/app.css`、`web/clock.js` | 內建頁面的深淺色票與時鐘配色 |
| `web/settings.html` | 三項設定的表單與外觀預覽 |
