# 0014 網頁通知

- 狀態：已採用（macOS 橋接）
- 日期：2026-11-03

## 背景

要確認網站要求開啟通知（Web Notifications API）時，APP 能不能把它變成系統通知。

macOS 的 WKWebView 本身不行：沒有公開的通知授權 API（`WKUIDelegate` 沒有對應的回呼），第三方 APP 嵌入的 WKWebView 一律拒絕。橋接前的實測結果（測試站，使用者手勢內呼叫）：

| 項目 | 結果 |
|------|------|
| `Notification.permission` 初始值 | `"default"` |
| `Notification.requestPermission()` | 立刻回 `"denied"`，不跳任何系統詢問 |
| `new Notification(...)` | 觸發 `error` 事件，沒有通知 |
| `PushManager` | 不存在，Web Push 也不能用 |

## 決策

macOS 自己補一層橋接，把網頁通知轉成 `UNUserNotificationCenter` 的系統通知：

- **注入 `notify.js`**：替換網頁的 `Notification`，並讓 `navigator.permissions.query({name: 'notifications'})` 回傳一致的狀態。只在主框架、安全來源（https，或 http 的 localhost）生效。
- **權限名單存在偏好設定**：`notifications` 欄位，key 是網站來源，值是 `granted` 或 `denied`。Go 把名單寫進 `notify.js` 原始碼（取代結尾的佔位字串）。腳本只留自己網站那一筆，網頁讀不到其他網站的權限。名單變動時原生層 `ba_set_notifications` 換掉舊的 user script。
- **訊息走 `WKScriptMessageHandlerWithReply`**（名稱 `baNotify`）：網頁的 `postMessage` 直接拿到 Promise 結果。原生層一律用 WebKit 給的 `frameInfo.securityOrigin` 判斷網站，不信任網頁帶的值，也只收主視窗的訊息。
- **兩段授權**：
  - 網站第一次要求時，APP 先以視窗 sheet 詢問「允許／不允許」。
  - 允許後再向 macOS 要 APP 的通知授權（第一次會跳系統詢問）。系統拒絕時提示到「系統設定 › 通知」開啟，回網頁 `default`，不記錄，下次再問。
  - 使用者的決定經 `goNotifyDecided` 存回偏好設定。
- **發通知**：
  - 標題、內文用網頁給的；副標題是網站主機名稱，讓使用者知道通知從哪來。
  - `silent` 為真時不出聲。
  - 同一網站相同 `tag` 會取代前一則。
  - 識別碼以網站來源開頭，`close()` 只能關自己網站的通知。
  - APP 在前景時也顯示橫幅。
- **點通知**：APP 帶到前景（含從 Dock 還原），發通知的頁面還在的話觸發網頁的 `click` 事件。
- **設定頁「網站通知」**：列出記住的網站與狀態，可移除（網站下次重新詢問）。Windows 隱藏這一區。
- **Windows 不做**：網頁通知交給 WebView2 自己處理，`platformSetNotifications` 不做事。
- **內建頁面的權限只放記憶體**：功能測試頁的來源是 `127.0.0.1` 加每次啟動都不同的埠號，存進偏好設定只會累積用不到的紀錄。`App.NotificationPermissions` 把這次執行期間的決定併進交給原生層的名單，重開 APP 後重新詢問。

## 後果

macOS 自動測試（測試站、從 .app 執行，見 [0008](0008-headless-verification.md)）：

| 情境 | 結果 |
|------|------|
| 名單記 `granted` | `Notification.permission`、`permissions.query` 都是 `granted`；`new Notification` 觸發 `show`，`close()` 正常 |
| 名單記 `denied` | 兩者都是 `denied`；`new Notification` 觸發 `error` |
| 名單沒有這個網站 | `requestPermission()` 停在等待，視窗多出 260×155 的詢問 sheet |
| 不在 .app 裡執行（`go build` 的執行檔） | 補丁照常注入，`requestPermission()` 回 `default`，不當掉 |
| iframe | 保留 WebKit 原本的 `Notification`（`default`，要求會被拒） |

自動測試按不到 sheet 與系統詢問，以下要人工確認：按「允許」後系統詢問出現、通知顯示在通知中心、點通知會把 APP 帶到前景。

## 注意事項

- **系統授權綁定 bundle id 與簽章**：ad-hoc 簽章的開發版每次重編可能被視為不同 APP，系統通知授權要重給；正式簽章後才穩定。
- **APP 名單和系統開關是兩層**：APP 記的是「哪些網站可以發」；整個 APP 能不能出通知看「系統設定 › 通知」。實測 APP 還沒取得系統授權時，`addNotificationRequest` 沒有回錯誤，網頁仍收到 `show`。
- **佔位字串只能出現一次**：`platform_darwin.go` 只取代第一個出現的佔位字串。寫進註解會讓真正的呼叫留著未定義的名稱，整份補丁失效（網頁看到的又是 WebKit 原本的 `Notification`）。
- **不支援**：
  - `icon`、`actions`、`image`、`badge`（系統通知一律用 APP 圖示）；
  - Service Worker 的 `showNotification` 與 Web Push；
  - iframe 與 Document PiP 小視窗內的通知；
  - 使用者在通知中心滑掉時，網頁收不到 `close` 事件。
- **同時只問一個網站**：詢問中同一網站再要求會一起等結果；其他網站直接回 `default`。
- **設定頁存檔會蓋掉名單**：設定頁開著時有網站被允許，再按儲存會用頁面載入時的名單覆蓋。跟置頂開關一樣，偏好設定的讀寫不是原子操作。
- **上架 Mac App Store 可用**：`UNUserNotificationCenter` 是公開 API，但審查說明要寫清楚通知內容來自使用者自訂的網站。
- **Windows WebView2 理論上可用但未驗證**：WebView2 是 Chromium，支援 Notifications API，預設會跳權限詢問。允許後是否顯示成 Windows 系統通知、go-webview2 有沒有攔截 `PermissionRequested`，都要實機確認。
