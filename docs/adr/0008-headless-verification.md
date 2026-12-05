# 0008 沒有螢幕權限時的自動驗收方式

- 狀態：已採用
- 日期：2026-11-03

## 背景

開發環境的終端機沒有「螢幕錄製」與「輔助使用」權限：`screencapture` 拍不到畫面，AppleScript 的 System Events 無法點選單。要驗證換頁分流、子母畫面、離線頁，需要不靠截圖與 UI 自動化的方法。

## 決策

在 `debug.go` 加一組只在 `BROWSER_APP_DEBUG=1` 時生效的掛鉤：

| 環境變數／binding | 作用 |
|-------------------|------|
| `BROWSER_APP_DEBUG=1` | 每頁載入後把網址、標題、PiP 等能力印到 stdout |
| `BROWSER_APP_EVAL` | 額外注入一段 JS，在每頁 `load` 後執行 |
| `BROWSER_APP_DRY_EXTERNAL=1` | 要交給預設瀏覽器的網址只印 `[external] …`，不真的開 |
| `BROWSER_APP_URL` | 這次啟動改開指定網址（不經閘門頁、不改設定） |
| `__baLog(msg)` | 頁面回報訊息到 stdout |
| `__baClick(x, y)` | macOS：在網頁座標合成原生滑鼠點擊，WebKit 視為真的使用者手勢（`isTrusted=true`） |
| `__baDebugCommand(n, location.href)` | 送選單指令（例如 7 切換子母畫面、8／9 放大縮小） |

## 後果

- 已用這套方式驗收：閘門頁轉址、跨網站連結／`target=_blank`／手勢內 `window.open` 交給外部、非手勢 `window.open` 被擋、影片 PiP（`enterpictureinpicture` 事件與 `pictureInPictureElement`）、APP 層級子母畫面切換與縮放（`innerWidth`／`innerHeight`）、`?pip=1` 精簡版切換。
- 視覺效果（時鐘外觀、動畫）仍需人工看。

## 注意事項

- **JS 的 `element.click()` 不算使用者手勢**：`requestPictureInPicture()`、`video.play()` 有聲播放都會 `NotAllowedError`。要測這類功能必須用 `__baClick`。
- **`__baClick` 會把 APP 叫到最前面**：`NSApp sendEvent` 前要 `activateIgnoringOtherApps` 與 `makeKeyAndOrderFront`，否則事件送不到 WebView。
- **`BROWSER_APP_EVAL` 會在每一頁執行**，包含閘門頁；要分辨頁面時看 `location.href`，跨頁狀態用 `sessionStorage`。
- **驗收會寫入真的設定檔**：切換子母畫面會把尺寸存回 `config.json`，測完記得刪除或還原。
- **正式使用不要開 debug**：這些 binding 會注入外部網站，見 [0005](0005-local-server-security.md)。
