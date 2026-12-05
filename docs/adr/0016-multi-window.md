# 0016 多視窗：每個網址一個獨立視窗

- 狀態：提議
- 日期：2026-11-04

## 背景

使用者有多個常用網址，希望各開一個獨立視窗，且部分功能可以每個視窗分開設定（例如首頁、子母畫面、置頂、名單）。

目前整個程式是單視窗架構，兩端都綁死一個實例：

- Obj-C 端用全域變數持有唯一的視窗與 webview（`gWindow`、`gWebView`），子母畫面、置頂、Document PiP、通知的狀態也都是全域單例（`gFloating`、`gSavedFrame`、`gOnTop`、`gDocPipPanel`、`gNotifyPerms` 等）。
- C 介面（`platform_darwin.h`）除了 `ba_create` 都不帶視窗識別；cgo 回呼（`goDecideNavigation`、`goLoadFailed`、`goMenuCommand`、`goNotifyDecided`、`goWillTerminate`）也不帶，進 Go 後一律用全域 `theApp`。
- `Config` 只有一組 `HomeURL`、`PipURL`、名單等欄位；設定頁儲存後固定回全域 `homeURL`。
- `windowWillClose:` 關掉主視窗就結束 APP；視窗位置用 APP 名稱當 frame autosave name，只有一個。
- 網站資料用 WKWebView 預設的持久 data store（[0011](0011-cookies-website-data.md)）；每視窗獨立 data store 的 `dataStoreForIdentifier:` 要 macOS 14，專案最低 13.0（[0015](0015-own-wkwebview-layer.md)）。

純函式的部分已經不綁實例：`decideNavigation`、`listBlockReason` 吃傳入的設定；離線閘門頁由 query 的 `target` 決定探測對象，各視窗帶自己的網址即可。

## 決策

技術上可行，只做 macOS；Windows 維持單視窗、只保證交叉編譯。

### 設定：視窗設定檔（profile）

- `Config` 新增 `Windows []WindowProfile`，每個 profile 一組「每視窗」欄位：
  - `ID`（穩定識別，建立後不變）、`Name`（顯示在視窗標題與選單）
  - `HomeURL`、`NavPolicy`
  - `PipURL`、`PipWidth`、`PipHeight`
  - `StartupWindow`、`AlwaysOnTop`
  - `Allowlist`、`Blocklist`、`AllowlistMode`
  - `OpenAtLaunch`（啟動時是否自動開這個視窗）
- 留在全域：`Theme`（`NSApp.appearance` 本來就是 APP 層級）、`Notifications`（以網站來源為 key，跟視窗無關）。
- 遷移：舊設定檔的頂層欄位搬成第一個 profile，`ID` 固定為 `main`，`OpenAtLaunch` 為 true；讀到舊格式時自動轉換，存檔只寫新格式。
- `normalizeConfig` 逐一正規化每個 profile，`listBlockReason` 用各自的名單檢查各自的首頁與子母畫面網址；至少保留一個 profile。
- ~~新增 `ConfigStore.Update(func(*Config))`~~：1.2.0 已先加入 `ConfigStore.Update(func(*Config) error)`（在 `saveMu` 內讀、改、存），`rememberPipSize`、`ToggleOnTop`、`/api/config` 都已改用；多視窗沿用即可。

### 原生層：視窗登錄表

- Obj-C 新增 `BAWindow` 物件，持有一個視窗的 `NSWindow`、`WKWebView`、子母畫面狀態（floating、saved frame、saved level/behavior）、置頂狀態；以整數 `wid` 為 key 放在登錄表。
- C 介面除了 APP 層級的（主題、通知權限、選單、執行迴圈）一律加 `int wid` 參數；cgo 回呼一律帶 `wid`。
- WK delegate 裡的 `webView == gWebView` 比對改成「由 webview 查 `wid`」。
- Go 端 `App` 改持有 `map[wid]*Window`，`Window` 記 `profileID`、`view`、`pip`、`pipReturnURL`；`HandleNavigation` 等依 `wid` 取對應 profile 的設定。
- user script（`docpip.js`、`notify.js`）在每個 webview 建立時注入；`ba_set_notifications` 改成對所有 webview 迴圈。

### 視窗行為

- 選單指令作用於前景視窗（由 key window 查 `wid`），「子母畫面模式」「視窗置頂」的打勾依前景視窗更新。
- 「檔案」選單新增「開啟視窗」子選單，列出所有 profile；已開的就帶到前景，不重複開同一個 profile。
- 關視窗不再直接結束 APP；最後一個視窗關閉時才結束（`applicationShouldTerminateAfterLastWindowClosed` 回 YES），沿用目前「關窗＝結束」的手感。
- 視窗位置：frame autosave name 改成每個 profile 一個；`main` 沿用 APP 名稱，升級後位置不跑掉。
- 視窗標題：`Name` 加上網頁標題。

### 各功能的範圍

| 功能 | 範圍 | 說明 |
|------|------|------|
| 首頁、換頁政策、名單 | 每視窗 | 純函式改吃該視窗的 profile |
| APP 層級子母畫面 | 每視窗 | 每個視窗各自進出、各自記住大小 |
| Document PiP | 全域一個 | 同時只開一個小視窗，另一個視窗開新的會關掉舊的，避免多個浮動面板疊在一起 |
| 視窗置頂、開啟時滿版 | 每視窗 | |
| 深色模式 | 全域 | APP 層級外觀 |
| 網頁通知權限 | 全域 | 以網站來源為 key；點通知回到發出通知的那個視窗 |
| 網站資料（cookie 等） | 全域共用 | 見下一節 |
| 清除網站資料 | 全域 | 清整個預設 data store |

### 網站資料先共用，獨立登入另議

- 第一版所有視窗共用預設 data store：同一網站在各視窗是同一個登入狀態，這也是一般瀏覽器開多個視窗的行為。
- 「每視窗獨立登入」（例如同一網站兩個帳號）要 `dataStoreForIdentifier:`（macOS 14+）。可選做法：
  - `@available(macOS 14.0, *)` 判斷，13 退回共用並在設定頁停用選項；
  - 或把最低版本拉到 14。
  - 兩者都等確定有需求再決定，不在第一版做。

### 設定頁

- `settings.html` 改成「通用」＋每個視窗一個頁籤，可新增、刪除（`main` 以外）、改名；新增時複製目前視窗的設定。
- 從視窗開設定頁時帶 `wid`，返回與儲存後回到該視窗自己的首頁。
- `/api/config` 仍讀寫整份設定，維持 [0005](0005-local-server-security.md) 的 token 邊界。
- 存檔後的 `onSave` 對每個已開視窗套用置頂；首頁改了不自動換頁，跟現在一樣。

## 後果

- 改動面大，但多半是機械式的「全域單例 → 依 `wid` 查表」。拆階段做，每階段都能單獨驗收：
  1. Go 設定結構、遷移、`Update`，加單元測試（不需要 GUI）。
  2. 原生層登錄表與 `wid` 參數，仍只開一個視窗；用現有驗收腳本確認行為不變。
  3. 開多個視窗、選單、關閉與結束規則、每視窗位置。
  4. 設定頁的視窗頁籤。
- 上架：不用新增 entitlement；屬於新功能，送審版本要更新描述與截圖。

## 注意事項

- **通知識別碼要帶 `wid`**：目前以來源開頭、同 tag 取代；兩個視窗開同一網站時會互相覆蓋或誤關。點通知回前景的 `userInfo` 也要帶 `wid`。
- **通知詢問 sheet 同時只能一個**：要掛在發出請求的視窗上，其他視窗的請求排隊。
- **清除網站資料的完成回呼是單一的**：多視窗下仍維持「同時只能清一次」，清完要重新載入所有視窗。
- **結束流程**：`appWillTerminate:` 要對每個在子母畫面中的視窗記住大小並還原一般大小再存位置，不能只處理一個。
- **Dock 重開**：最後一個視窗關閉就結束，所以不用處理 reopen；若之後改成「關窗不結束」，要補 `applicationShouldHandleReopen:`。
- **WKProcessPool**：不自訂；多個 `WKWebViewConfiguration` 共用預設 data store 時 cookie 共用，實作時要實測確認。
- **Windows**：`View` 介面加 `wid` 後，Windows 實作只支援單一視窗（第一個 profile），確保交叉編譯通過即可。
