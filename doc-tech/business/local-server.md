---
title: 本機頁面伺服器與安全邊界
updated: 2026-11-12
sources:
  - server.go
  - main.go
  - web/settings.html
  - web/offline.html
  - web/blocked.html
  - web/diagnostics.html
adr:
  - docs/adr/0005-local-server-security.md
  - docs/adr/0004-offline-gate-three-clock.md
  - docs/adr/0006-app-store-feasibility.md
---

# 本機頁面伺服器與安全邊界

APP 的內建頁面（偏好設定、離線閘門、封鎖頁、功能測試）與它們用到的 API，由 `server.go` 的 `LocalServer` 在 `127.0.0.1` 隨機埠提供。外部網站與內建頁面是不同 origin，外部網站拿不到每次啟動產生的 token，就讀不到、也改不了設定。選這個做法的理由見 [ADR 0005](../../docs/adr/0005-local-server-security.md)。

## 觸發情境

- APP 啟動時 `main` 呼叫 `startLocalServer`。
- App 要顯示內建頁面時，呼叫 `SettingsURL`、`OfflineURL`、`BlockedURL` 產生帶 token 的網址。
- 內建頁面以 `fetch` 呼叫 `/api/*`，或在 `<head>` 載入 `/theme.js`。

## 流程

1. `startLocalServer` 以 `net.Listen("tcp", "127.0.0.1:0")` 取隨機埠，用 `crypto/rand` 產生 16 bytes 隨機值、轉成 32 字元 hex 當 token；記下 `host`（`127.0.0.1:<埠>`）與 `origin`（`http://127.0.0.1:<埠>`）。
2. 用 `fs.Sub` 取出 `go:embed` 內嵌的 `web/` 目錄，`/` 交給 `http.FileServer` 提供靜態檔。
3. 註冊 API：`/api/config`（`handleConfig`）、`/api/probe`（`handleProbe`）、`/theme.js`（`handleTheme`）、`/api/clear-data`（`handleClearData`）。
4. 整個 mux 外包一層 `guard`，`ReadHeaderTimeout` 5 秒，在背景 goroutine `Serve`。
5. 每個請求先過 `guard`：`Host` 標頭不等於 `host` → 403；通過則加 `Referrer-Policy: no-referrer` 與 `Cache-Control: no-store`。
6. 需要授權的 handler 再呼叫 `authorized`：查詢參數 `token` 與伺服器 token 完全相等才放行。

### 網址產生器

| 方法 | 產生的網址 | 查詢參數 |
|---|---|---|
| `SettingsURL(back)` | `/settings.html` | `token`、`back`（返回時要回去的網址） |
| `OfflineURL(target)` | `/offline.html` | `token`、`target`（要探測的網址） |
| `BlockedURL(target, reason, rule)` | `/blocked.html` | `token`、`url`、`reason`、`rule` |

`IsLocal(raw)` 判斷網址的 origin 是否等於本機伺服器，App 用它決定「內建頁面不探測、不比對名單」。

### API 一覽

| 路徑 | 方法 | token | 行為 |
|---|---|---|---|
| `/api/config` | GET | 要 | 回傳目前整份 `Config` |
| `/api/config` | POST | 要 | 讀最多 64 KiB JSON、以 `ConfigStore.Update` 把有帶的欄位合併到目前設定，回傳正規化後的整份設定；細節見 [偏好設定](settings.md) |
| `/api/probe?url=` | 任何 | 要 | 先以 `normalizeWebURL(url, true)` 驗證，再呼叫 `probe`，回 `{ok, error}` |
| `/api/clear-data` | POST | 要 | 呼叫 `OnClearData` 註冊的函式，清完才回應 |
| `/theme.js` | 任何 | 不要 | 回傳一行 JS，把 `document.documentElement.dataset.theme` 設成目前外觀 |
| 其他（靜態檔） | 任何 | 不要 | 內嵌 `web/` 的檔案 |

## 業務規則

- 只聽 `127.0.0.1`，埠號與 token 每次啟動都不同，不寫進設定檔。
- `Host` 檢查擋 DNS rebinding；所有回應不快取、不送 Referer，避免帶 token 的網址外流。
- 靜態頁本身不檢查 token：頁面從自己的網址讀 `token`，再帶去呼叫 API。token 錯誤時頁面能開，但 API 一律 403。
- `/theme.js` 刻意不檢查 token（外觀不是機密），讓頁面在畫面出現前同步標好 `data-theme`，切換時不閃爍。
- `probe` 用獨立的 `http.Client`，逾時 4 秒；連不上、逾時、TLS 錯誤、HTTP 5xx 算失敗，4xx 算成功；回應本文最多讀 64 KiB 後丟棄。
- `/api/probe` 只接受 http／https 網址，加上 token 檢查，外部網站無法拿它掃描內網。
- 內建頁面之間以相對網址互連並沿用 token：離線頁、封鎖頁連到 `settings.html?token&back`，設定頁連到 `diagnostics.html`，功能測試頁再連回設定頁。

## 例外與平台差異

- 錯誤回應格式：未授權 `403 {"error":"forbidden"}`；`/api/config` JSON 解析失敗 `400 {"error":"格式錯誤"}`、存檔驗證失敗 `400 {"error":"<原因>"}`；不支援的方法回 405 無內容。
- `/api/clear-data`：`OnClearData` 尚未註冊 → `503 {"error":"尚未就緒"}`；清除失敗 → 500 帶錯誤訊息（Windows 一律回「Windows 尚未支援清除網站資料」）；成功 `{"ok":true}`。
- `OnClearData` 用 mutex 保護：伺服器比 App 先啟動，清除實作在 `main` 建好 App 後才接上。
- listen 失敗時 `main` 以 `fatal` 結束。Mac App Store 沙盒缺 `com.apple.security.network.server` 就會走到這裡，見 [ADR 0006](../../docs/adr/0006-app-store-feasibility.md)。
- debug binding 與 Windows 的 `__baDecide`、`__baCommand` 會注入每一頁，不受本機伺服器的 token 保護，風險說明見 ADR 0005 的注意事項。

## 相關設定

無。伺服器本身沒有可調設定；`/theme.js` 讀的是 `theme` 欄位。

## 相關程式

| 位置 | 角色 |
|---|---|
| `server.go` 的 `startLocalServer` | listen、token、路由、背景服務 |
| `server.go` 的 `guard`、`authorized` | Host 檢查、安全標頭、token 比對 |
| `server.go` 的 `SettingsURL`、`OfflineURL`、`BlockedURL`、`IsLocal` | 內建頁面網址與 origin 判斷 |
| `server.go` 的 `handleConfig`、`handleProbe`、`handleTheme`、`handleClearData`、`probe` | API 實作 |
| `server.go` 的 `OnClearData` | 延後註冊清除網站資料的實作 |
| `main.go` 的 `main` | 啟動伺服器、接上 `ClearWebsiteData` |
| `web/*.html` | 讀 `token` 查詢參數、呼叫 API 的內建頁面 |
