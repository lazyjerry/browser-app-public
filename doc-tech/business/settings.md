---
title: 偏好設定
updated: 2026-11-12
sources:
  - config.go
  - server.go
  - main.go
  - app.go
  - web/settings.html
  - web/offline.html
adr:
  - docs/adr/0005-local-server-security.md
  - docs/adr/0009-startup-window.md
  - docs/adr/0010-dark-mode.md
  - docs/adr/0011-cookies-website-data.md
  - docs/adr/0012-url-lists.md
  - docs/adr/0013-always-on-top.md
  - docs/adr/0014-web-notifications.md
---

# 偏好設定

使用者在內建的偏好設定頁（`web/settings.html`）修改首頁、視窗、外觀、換頁政策、網址名單、子母畫面與通知權限。設定由 `config.go` 的 `ConfigStore` 讀寫，所有欄位在伺服器端正規化後才存檔，存檔後 App 立即套用需要即時生效的項目。

## 觸發情境

- 使用者用「偏好設定」指令開設定頁（`Command` 的 `CmdPreferences`，見 [選單、快捷鍵與指令分派](menu-commands.md)）。
- 離線頁、封鎖頁上的「偏好設定」連結。
- 離線頁直接改首頁網址；選單切換視窗置頂；子母畫面記住大小；網站通知權限的決定。這些都經 `ConfigStore.Update` 以目前設定為底修改後存檔。

## 流程

1. `Command(CmdPreferences)` 以目前頁面當 `back` 開 `SettingsURL(back)`；目前頁面是內建頁面時改用 `HomeURL` 當 `back`。
2. 設定頁 `load` 以 `GET /api/config?token=` 讀整份設定填入表單；讀取失敗顯示「無法讀取設定（請從選單重新開啟偏好設定）」。
3. 使用者改外觀選項時，只在本頁預覽（改 `data-theme`），尚未套用到 APP 視窗。
4. 送出時組出表單上的所有欄位（含 `notifications`），只留跟載入時不同的欄位，`POST /api/config`。載入失敗時不送出，顯示同一句錯誤。
5. `handleConfig` 讀 JSON（上限 64 KiB），呼叫 `ConfigStore.Update`，以 `mergeConfigJSON` 把有帶的欄位蓋到目前設定上。
6. `Update` 持 `saveMu` 讀目前設定（`notifications` 先複製）、合併、`normalizeConfig`，失敗回錯誤、不存檔；成功則寫暫存檔 `config.json.tmp` 再 rename 成 `config.json`，更新記憶體中的設定，最後呼叫 `onSave` 回呼。
7. 設定頁收到成功回應，顯示「已儲存」並導到 `offline.html?target=<新首頁>`，以新首頁重新走離線閘門。
8. 「返回」連結：有 `back` 就以 `back` 走閘門頁，否則以目前首頁走閘門頁。

### 存檔後 App 的套用方式

- `main.go` 註冊的 `OnSave` 回呼在 HTTP goroutine 上被呼叫，用 `view.Dispatch` 丟回主執行緒，立即套用 `platformApplyTheme`、`platformSetOnTop`、`platformSetNotifications`。
- 其他欄位不靠回呼：`navPolicy`、名單在每次導覽時以 `store.Get()` 讀最新值；`pipURL`、`pipWidth`、`pipHeight` 在下次切換子母畫面時讀；`startupWindow` 下次開啟 APP 才生效；`homeURL` 由設定頁存檔後自己導過去。

## 業務規則

- 存放位置：`os.UserConfigDir()` 下的 `Localcove/config.json`（macOS 在 Application Support，Windows 在 `%AppData%`）。
- `normalizeWebURL(raw, required)`：去頭尾空白；空字串在必填時回「不可空白」；沒有 `://` 時，主機是本機或區網（`isLocalHost`：`localhost`、`*.localhost`、`*.local`、迴路與私有 IP，不分大小寫）補 `http://`，其他補 `https://`；只接受 http／https（否則「只支援 http 或 https」）；缺主機回「缺少主機名稱」。
- `normalizeConfig` 的規則：

| 欄位 | 正規化 |
|---|---|
| `homeURL` | 必填，經 `normalizeWebURL` |
| `pipURL` | 選填，有值才經 `normalizeWebURL` |
| `navPolicy` | 不是 `all` 一律改成 `cross-origin` |
| `startupWindow` | 不是 `normal` 一律改成 `maximized` |
| `pipWidth` | 不在 240～2000 改回 480 |
| `pipHeight` | 不在 160～2000 改回 320 |
| `theme` | 不是 `light`、`dark` 一律改成 `auto` |
| `allowlistMode` | 不是 `block` 一律改成 `external` |
| `allowlist`、`blocklist` | 經 `normalizeURLList`，語法錯誤時回「白名單…」「黑名單…」 |
| `notifications` | 只留 key 是 http／https 網站來源（不含路徑）、值是 `granted` 或 `denied` 的項目 |

- 首頁網址、子母畫面網址被黑名單擋下（「…被黑名單「規則」擋下」）或不在白名單內（「…不在白名單內」）時不給存，避免開 APP 就是封鎖頁。
- `POST /api/config` 是合併：沒帶的欄位維持目前設定；`notifications` 有帶就整份取代（設定頁移除網站才會生效）。設定頁只送改過的欄位、離線頁只送 `homeURL`，頁面開著時從選單切換置頂、子母畫面記住的大小都不會被頁面上的舊值蓋掉。
- 存檔一律串行（`saveMu`）：HTTP goroutine 與主執行緒同時存檔時，讀目前設定到寫檔之間不會插進另一次存檔。`Save` 以整份取代，只有不需要保留其他欄位時才用。
- 通知權限在設定頁只能「移除」，不能改成允許或封鎖；移除後網站下次要求時重新詢問。
- 內建頁面自己的通知權限只存記憶體（`App.NotificationPermissions`），不寫入設定檔。

## 例外與平台差異

- 讀檔時設定檔不存在 → 用 `defaultConfig()`。JSON 壞掉或 `normalizeConfig` 失敗 → 寫 log、把原檔備份成 `config.json.bak`（已有就覆寫），整份退回預設值，不報錯；下次存檔才不會讓原設定無從找回。JSON 缺的欄位則保留預設值。
- 存檔錯誤（格式、驗證或寫檔失敗）時記憶體設定不變、不呼叫 `onSave`，設定頁顯示伺服器回的錯誤訊息；連不上伺服器時顯示「儲存失敗」，不會停在「儲存中…」。
- 子母畫面寬高欄位的下限 240×160 與視窗最小尺寸一致，超出範圍時表單本身就擋下、提示使用者。
- `ToggleOnTop`、`rememberPipSize`、`SetNotificationPermission` 存檔失敗只寫 log。
- 設定頁的說明文字只寫 macOS 行為（目前只發布 macOS）。
- Windows：設定頁隱藏「網站通知」與「清除網站資料」區塊（以 `navigator.userAgent` 判斷）；`platformSetNotifications` 不做事；外觀只改標題列，外部網頁的 `prefers-color-scheme` 跟著系統。
- 清除網站資料走 `POST /api/clear-data`，不影響設定檔（含通知權限），見 [ADR 0011](../../docs/adr/0011-cookies-website-data.md)。

## 相關設定

| 設定欄位 | 作用 | 預設 |
|---|---|---|
| `homeURL` | 首頁網址 | `http://localhost:4546` |
| `navPolicy` | 換頁交給預設瀏覽器的範圍 | `cross-origin` |
| `startupWindow` | 開啟時視窗 | `maximized` |
| `alwaysOnTop` | 視窗置頂 | `false` |
| `theme` | 外觀 | `auto` |
| `allowlist`、`blocklist` | 網址名單（一行一條，`#` 開頭為註解） | 空 |
| `allowlistMode` | 白名單以外的處理 | `external` |
| `pipURL` | 子母畫面網址 | 空 |
| `pipWidth`、`pipHeight` | 子母畫面大小（點） | 480、320 |
| `notifications` | 各網站通知權限 | 空 |

## 相關程式

| 位置 | 角色 |
|---|---|
| `config.go` 的 `Config`、`defaultConfig` | 欄位與預設值 |
| `config.go` 的 `loadConfigStore`、`Get`、`Save`、`OnSave` | 讀檔、原子寫入、存檔回呼 |
| `config.go` 的 `normalizeConfig`、`normalizeWebURL`、`normalizeNotifications` | 伺服器端正規化 |
| `server.go` 的 `handleConfig` | `/api/config` 讀寫 |
| `main.go` 的 `main` | 註冊 `OnSave`，存檔後立即套用 |
| `app.go` 的 `Command`、`ToggleOnTop`、`SetNotificationPermission`、`rememberPipSize` | 開設定頁與其他存檔來源 |
| `web/settings.html` 的 `load`、表單 `submit` | 設定頁讀取、送出、返回 |
