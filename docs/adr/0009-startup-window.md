# 0009 開啟時預設滿版視窗

- 狀態：已採用
- 日期：2026-11-03

## 背景

APP 開啟時預設要滿版顯示，並可在偏好設定調整。

## 決策

- 偏好設定新增「開啟時的視窗」（`startupWindow`）：
  - `maximized`（預設）：鋪滿螢幕可用範圍，保留選單列與 Dock；Windows 用 `ShowWindow(SW_MAXIMIZE)`。
  - `normal`：一般視窗；macOS 還原上次的位置與大小，Windows 固定置中 1200×800。
- 設定檔沒有這個欄位或值不認得時一律視為 `maximized`，舊設定檔升級後就是滿版。
- 下次開啟 APP 時生效，`main.go` 在 `platformSetup` 之後呼叫 `platformStartupWindow`。

## 後果

- 預設開啟即滿版，子母畫面進出後回到滿版大小。
- 需要原生全螢幕時，macOS 用 ⌃⌘F 手動切換。

## 注意事項

- **「滿版」不用原生全螢幕**：全螢幕狀態下 `ba_set_floating` 會拒絕切換子母畫面，選單列也會被藏起來。
- **macOS 只有一般視窗模式才開自動儲存（`frameAutosaveName`）**：滿版模式若也自動儲存，會把滿版大小存成「上次大小」，切回一般視窗時仍然是滿版。
- **Windows 最大化的視窗不能直接改大小**：進入子母畫面前先 `ShowWindow(SW_RESTORE)`，離開時再 `SW_MAXIMIZE` 回去（`platformSetFloating` 的 `savedMaximized`）。尚未在 Windows 實機驗證。
- **`defaultConfig` 的 `StartupWindow` 與上面欄位隔一個空行**：避免 gofmt 重新對齊整組欄位，純屬 diff 可讀性，可以忽略。
