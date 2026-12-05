# 0004 離線閘門頁與內嵌 three.js 時鐘

- 狀態：已採用
- 日期：2026-11-03

## 背景

設定的網址打不開時（服務沒啟動、斷網），要顯示一個離線的本地時鐘畫面，用 three.js 製作，而且離線也要能跑。

只靠載入失敗事件來切換不夠：WebKit 對連線被拒、DNS 失敗、逾時的回報時機不同，HTTP 500 也不會觸發失敗事件，而且失敗後再 `loadHTMLString` 會弄亂上一頁／下一頁紀錄。

## 決策

- **閘門模式**：所有「開某個外部網址」的動作（啟動、回首頁、儲存設定、子母畫面網址）都先導到本機的 `offline.html?token=…&target=…`。頁面呼叫 `/api/probe` 探測目標：
  - 可連線 → `location.replace(target)`。
  - 不可連線 → 顯示 three.js 時鐘，每 10 秒自動重試，另有「立即重試」「偏好設定」按鈕。
  - 不可連線時另有首頁網址輸入欄（2026-11-07 加入）：預填目前首頁，按「儲存並重新連線」後讀整份設定、只換 `homeURL` 存回 `/api/config`，成功就 `location.replace` 到新網址的閘門頁；存檔錯誤（格式、名單擋下）顯示在欄位下方。子母畫面的小視窗（高度 ≤ 360px）不顯示。
- 已經在網站內、之後才斷線的情況，由 `didFailProvisionalNavigation` 呼叫 `HandleLoadFailed` 導回閘門頁。
- three.js 固定 0.170.0 的 `three.module.min.js`，放在 `web/vendor/`，用 `go:embed` 包進執行檔。`clock.js` 只在離線時才動態 `import()`，網站正常時不載入。
- 時鐘：表盤、刻度、時分秒針（秒針連續掃動）、深淺色兩套配色，跟著滑鼠傾斜，閒置時輕微擺動。數位時間與日期另外用 HTML 顯示。

## 後果

- 網站恢復後最多 10 秒自動回到網站，不需要使用者操作。
- 執行檔多約 690 KB（three.js）。
- `scripts/fetch-three.sh` 會檢查 SHA-256，檔案遺失或被改動時重新下載。

## 注意事項

- **three.js r171 起拆成兩個檔**：`three.module.min.js` 會再 `import './three.core.min.js'`，只內嵌一個檔就會壞。升級時要一起內嵌 core 檔，或改用打包工具。
- **一定要用 `location.replace`**：用 `location.href` 會在歷史紀錄留下閘門頁，按「上一頁」又回到閘門頁、再被轉回網站，形成迴圈。
- **探測把 5xx 與 TLS 錯誤都當成離線**：自簽憑證的內網站台會被判定為離線。要支援就得在 `probe()` 放寬，但同時 WKWebView 也會拒絕該憑證，需要另外處理。
- **探測 4 秒逾時**：很慢的網站可能被誤判離線，之後 10 秒會再試。
- **Content-Security-Policy 嚴格的頁面不受影響**：時鐘只在 APP 自己的本機頁裡跑，不注入到外部網站。
