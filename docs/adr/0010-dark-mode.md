# 0010 深色模式

- 狀態：已採用
- 日期：2026-11-03

## 背景

APP 要支援深色模式，可在偏好設定選淺色、深色，或跟隨系統自動切換。

## 決策

- 偏好設定新增「外觀」（`theme`）：`auto`（預設）、`light`、`dark`。不認得的值一律視為 `auto`。
- macOS：設定 `NSApp.appearance`（`auto` 設 nil 跟隨系統，`light` 設 Aqua，`dark` 設 DarkAqua）。WKWebView 跟著 APP 外觀，網頁收到的 `prefers-color-scheme` 也會變，支援深色的網站會自動換色。
- Windows：用 `DwmSetWindowAttribute(DWMWA_USE_IMMERSIVE_DARK_MODE)` 改標題列；`auto` 讀登錄檔 `AppsUseLightTheme`。
- 內建頁面（設定、離線時鐘、封鎖頁）載入 `/theme.js`，在 `<head>` 同步標上 `document.documentElement.dataset.theme`，CSS 依 `[data-theme]` 決定色票，離線時鐘的 three.js 材質也照這個值。
- 存檔後立即套用：`ConfigStore.OnSave` 回呼丟回主執行緒呼叫 `platformApplyTheme`，不用重開 APP。

## 後果

- macOS 上 APP 視窗、內建頁面、外部網頁三者外觀一致。已驗證：系統是淺色時設 `dark`，外部網頁的 `matchMedia('(prefers-color-scheme: dark)')` 為 true；從設定頁存檔後回到網站即生效。
- Windows 的外部網頁仍跟隨系統設定，只有標題列與內建頁面照偏好設定（go-webview2 沒有開放 `PreferredColorScheme`）。

## 注意事項

- **深色色票在 `app.css` 寫兩份**：一份在 `@media (prefers-color-scheme: dark)` 底下（`auto`），一份在 `[data-theme=dark]`（強制深色）。Windows 的 WebView2 不受 APP 外觀影響，強制深色只能靠 `data-theme`，兩份要一起改。
- **`/theme.js` 不檢查 token**：外觀不是機密，而且 `<script src>` 帶 token 會讓 token 出現在更多地方。
- **設定頁切換外觀是先預覽**：選了選項只改這一頁的 `data-theme`，按儲存後才套用到 APP 視窗。
- Windows 的標題列切換尚未在實機驗證。
