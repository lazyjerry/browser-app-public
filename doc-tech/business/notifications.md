---
title: 網頁通知
updated: 2026-11-12
sources:
  - notify.js
  - platform_darwin.go
  - platform_darwin.m
  - app.go
  - config.go
  - main.go
  - platform_windows.go
  - web/settings.html
  - web/diagnostics.html
adr:
  - docs/adr/0014-web-notifications.md
---

# 網頁通知

macOS 的 WKWebView 會直接拒絕網頁通知，APP 注入 `notify.js` 換掉網頁的 `Notification`，把要求權限與發通知轉給原生層，變成 macOS 系統通知。各網站的決定記在偏好設定，使用者可在設定頁移除。Windows 不做橋接，交給 WebView2。背景見 [ADR 0014](../../docs/adr/0014-web-notifications.md)。

## 觸發情境

- 網頁呼叫 `Notification.requestPermission()`、`new Notification(...)`、`notification.close()`，或用 `navigator.permissions.query({name: 'notifications'})` 查狀態。
- 使用者點系統通知。
- 偏好設定存檔（含在「網站通知」移除某個網站）。

## 流程

**注入**

1. 啟動與每次 `OnSave` 時，`platformSetNotifications` 以 `App.NotificationPermissions` 的結果（偏好設定的名單＋這次執行期間內建頁面的決定）序列化成 JSON，取代 `notify.js` 結尾的 `__BA_NOTIFY_PERMISSIONS__` 佔位字串。
2. `ba_set_notifications` 更新原生層的 `gNotifyPerms`，再移除所有 user script、留下非 `// ba-notify` 開頭的，依原順序加回並附上新的 `notify.js`。新名單只對之後載入的頁面生效。
3. `notify.js` 只在有 `baNotify` 訊息通道、頂層框架、安全來源、http／https 協定時生效，從名單取出自己來源那一筆當 `permission`，沒有就是 `default`。

**要求權限**

1. `requestPermission` 在 `permission` 已是 `granted`／`denied` 時直接回傳；`default` 才送 `{type: 'request'}`。
2. 原生 `didReceiveScriptMessage` 以 WebKit 給的 `frameInfo` 算來源（`notifyOrigin`），只收主視窗、主框架、https 或 http 的 localhost／`*.localhost`／`127.0.0.1`；不符或不在 .app 內執行一律回錯。
3. `requestNotifyPermission`：名單已有就回該值；正在問同一網站就排隊等同一個結果；正在問別的網站就回 `default`。
4. 否則以視窗 sheet 問「「<主機>」想要傳送通知」：按「不允許」→ `denied`；按「允許」→ 向 `UNUserNotificationCenter` 要求 Alert＋Sound 授權。系統允許 → `granted`；系統拒絕 → 跳提示請到「系統設定 › 通知」開啟，結果 `default`。
5. `finishNotifyPrompt`：結果不是 `default` 時先寫進 `gNotifyPerms`，再經 `goNotifyDecided` 交給 `App.SetNotificationPermission`；然後回覆所有排隊中的要求。

**記錄決定（`App.SetNotificationPermission`）**

- 來源等於本機伺服器來源（內建頁面）：只寫進記憶體的 `localNotify`，立即重新呼叫 `platformSetNotifications`。
- 其他網站：複製設定裡的名單、寫入 `granted` 或 `denied` 後 `Save`；存檔成功由 `OnSave` 重新注入。存檔失敗只寫 log。

**發通知與關閉**

1. `new Notification(title, options)`：`permission` 不是 `granted` 就非同步觸發 `error`；否則送 `{type: 'show', id, title, body, tag, silent}`。
2. `showNotification` 再以 `gNotifyPerms` 確認 `granted`，組出識別碼「來源＋`\ntag:<tag>`」或「來源＋`\nid:<UUID>`」，標題、內文照網頁給的，副標題是主機名稱，`silent` 為真時不出聲，同一來源歸成同一串。送出成功回識別碼，網頁觸發 `show`；失敗觸發 `error`。
3. `close()`：送 `{type: 'close', identifier}`，原生層確認識別碼以自己來源開頭才移除已送達與排程中的通知；網頁一律非同步觸發 `close`。

**點通知**

- `didReceiveNotificationResponse`：使用者點的是通知本身時，APP 帶到前景、縮到 Dock 的視窗還原，再對主頁面執行 `__baNotifyEvent(id, 'click')`；頁面還留著那個通知物件才觸發 `click`。
- `willPresentNotification`：APP 在前景時也顯示橫幅、列入通知中心並出聲。

## 業務規則

- `normalizeNotifications`：只留值是 `granted`／`denied`、key 是 http／https 且不含路徑的來源（等於 `originOf` 的結果）；其他項目存檔時直接丟掉。
- 名單沒有該網站 → 網頁看到 `default`，`permissions.query` 回 `prompt`；`granted`／`denied` 兩邊一致。
- 網頁讀不到其他網站的權限：注入的是完整名單，但腳本只取自己來源那一筆。
- 原生層發通知前再查一次權限，不信任網頁端的狀態；`close` 只能關自己網站的通知。
- 同一網站相同 `tag` 會取代前一則通知。
- 內建頁面（功能測試）的權限只在這次執行期間有效，不寫進設定檔，重開 APP 後重新詢問。
- 設定頁「網站通知」列出名單（已允許／已封鎖），按「移除」只改頁面暫存，按「儲存並開啟首頁」後才生效；移除後該網站下次重新詢問。
- 設定頁只在使用者移除過網站時才送 `notifications`，送了就整份取代名單；沒動名單時儲存不影響通知權限。

## 例外與平台差異

- 沒包成 .app 直接執行時（`bundleIdentifier` 為 nil）不設通知中心 delegate，訊息一律回錯；補丁仍注入，`requestPermission` 落回 `default`。
- 系統通知授權綁定 bundle id 與簽章：ad-hoc 簽章的開發版重編後可能要重新授權。
- 不支援：`icon`、`actions`、`image`、`badge`；Service Worker 的 `showNotification` 與 Web Push；iframe 與 Document PiP 小視窗內的通知；使用者在通知中心滑掉時網頁收不到 `close`。
- 頁面重新整理後，舊通知的 id 前綴（每頁隨機的 `pageKey`）對不上新頁面，點舊通知只會把 APP 帶到前景。
- 已載入的頁面拿到的是注入當下的名單；設定頁移除網站後，已開著的頁面仍以為是 `granted`，但原生層會拒絕發送，網頁收到 `error`。
- Windows：不注入 `notify.js`，`platformSetNotifications` 不做事，設定頁以 User-Agent 判斷後隱藏「網站通知」區；網頁通知完全由 WebView2 處理，實際行為尚未驗證。

## 相關設定

| 設定欄位 | 作用 | 預設 |
|---|---|---|
| `notifications` | 各網站來源的通知權限，值是 `granted` 或 `denied`；只有 macOS 用到 | `{}` |

## 相關程式

| 位置 | 角色 |
|---|---|
| `notify.js` | 網頁端 `Notification` 與 Permissions API 補丁 |
| `platform_darwin.go` `platformSetNotifications`、`goNotifyDecided` | 名單寫入補丁、決定回傳 Go |
| `platform_darwin.m` `ba_set_notifications`、`didReceiveScriptMessage`、`notifyOrigin`、`requestNotifyPermission`、`finishNotifyPrompt`、`showNotification`、`closeNotification` | 原生權限檢查、詢問與系統通知 |
| `platform_darwin.m` `willPresentNotification`、`didReceiveNotificationResponse`、`ba_setup` | 前景顯示、點通知、註冊 `baNotify` 與 delegate |
| `app.go` `SetNotificationPermission`、`NotificationPermissions` | 記錄決定、合併內建頁面權限 |
| `config.go` `normalizeNotifications`、`NotifyGranted`、`NotifyDenied` | 名單正規化 |
| `main.go` `main` | 啟動與存檔後重新注入 |
| `platform_windows.go` `platformSetNotifications` | Windows 不做事 |
| `web/settings.html` | 「網站通知」列表與移除 |
| `web/diagnostics.html` | 通知測試項目 |
