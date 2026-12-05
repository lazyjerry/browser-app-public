# 0005 本機 HTTP 伺服器的安全邊界

- 狀態：已採用
- 日期：2026-11-03

## 背景

偏好設定頁與離線頁需要讀寫設定、探測網址。用 webview 的 JS binding 可以做，但 binding 會注入到**每一個**頁面，包含外部網站；而且 `loadHTMLString` 的頁面在兩個平台的 origin 行為不一致。改用 APP 內建的本機 HTTP 伺服器提供頁面與 API。

## 決策

- 只聽 `127.0.0.1`、隨機埠。
- 每次啟動產生隨機 token，所有 API 要求帶 `?token=`，比對不符就拒絕。
- 檢查 `Host` 標頭必須等於 `127.0.0.1:<埠>`，擋 DNS rebinding。
- 回應加 `Referrer-Policy: no-referrer`（token 在網址裡，不能從本機頁的連結外流）與 `Cache-Control: no-store`。
- 設定以原子寫入（暫存檔＋rename）存到使用者設定目錄：macOS `~/Library/Application Support/Localcove/config.json`、Windows `%AppData%\Localcove\config.json`。
- 設定值在伺服器端正規化：網址只接受 http／https，`localhost`、`127.0.0.1` 自動補 `http://`，其他補 `https://`；子母畫面寬高超出範圍時改回預設值。

## 後果

- 外部網站拿不到 token，就讀不到也改不了設定；`/api/probe` 也無法被拿來當內網掃描器。
- 設定頁與離線頁跟外部網站是不同 origin，彼此的 localStorage、Cookie 互不干擾。

## 注意事項

- **Mac App Store 沙盒要加 `com.apple.security.network.server`**：沒有這個 entitlement，本機伺服器 listen 會失敗，整個 APP 只剩白畫面。見 [0006](0006-app-store-feasibility.md)。
- **ATS 要放行**：一般網站可能是 http，Info.plist 要有 `NSAllowsArbitraryLoadsInWebContent`；本機伺服器靠 `NSAllowsLocalNetworking`。已寫在 `packaging/Info.plist`。
- **debug 用的 JS binding 會注入每一頁**：`__baLog`、`__baClick`、`__baDebugCommand` 只在 `BROWSER_APP_DEBUG=1` 時存在，正式使用不要開，否則外部網站能合成點擊、切換子母畫面。
- **Windows 的 `__baDecide`、`__baCommand` binding 也注入每一頁**：外部網站可以呼叫它們開預設瀏覽器或切換子母畫面。`__baDecide` 開外部網址前仍經過 `externalAllowed` 與自訂 scheme 的手勢檢查，風險跟網頁自己 `window.open` 相當；但這是 go-webview2 缺事件下的妥協，見 [0007](0007-windows-webview2.md)。
