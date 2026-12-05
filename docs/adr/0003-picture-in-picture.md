# 0003 子母畫面：APP 層級浮動視窗 ＋ Document PiP（網頁影片 PiP 已移除）

- 狀態：已採用
- 日期：2026-11-03

## 背景

需求要支援子母畫面，並以測試站（`http://localhost:4546`）自帶的子母畫面按鈕驗收。子母畫面有三種做法，各平台支援度不同：

| 做法 | macOS WKWebView | Windows WebView2 |
|------|-----------------|------------------|
| Document Picture-in-Picture API（可互動的置頂小視窗） | 原生不支援（Chromium 專屬），APP 自己補上（決策 3） | 不確定，WebView2 未必開放，待實機確認 |
| 影片 PiP（`video.requestPictureInPicture()`） | 預設**不能用**，要開私有偏好設定 | 支援（Chromium 內建） |
| APP 自己把視窗縮小置頂 | 可以，自己做 | 可以，自己做 |

測試站的邏輯：有 Document PiP 就開可互動小視窗（載入 `/?pip=1` 精簡版）；沒有就退回「canvas `captureStream()` → `<video>` → 影片 PiP」的唯讀預覽。

## 決策

三條路並行：

1. **網頁影片 PiP（2026-11-03 移除）**：macOS 原本在 `ba_setup` 用 KVC 打開 WKPreferences 的私有設定 `allowsPictureInPictureMediaPlayback`，讓網頁的子母畫面按鈕可以用。補上 Document PiP（決策 3）之後，測試站的子母畫面按鈕改開可互動小視窗，不再走影片 PiP。只為了少數直接呼叫 `video.requestPictureInPicture()` 的網站保留私有 API 並不划算，上架 Mac App Store 時也必須拿掉，因此移除。現在 macOS 上網頁影片無法進入系統子母畫面；Windows 的影片 PiP 由 WebView2 內建，不受影響。
2. **APP 層級子母畫面**（⇧⌘P／Ctrl+Shift+P）：整個視窗縮到螢幕右下角、浮在其他視窗上、跟著切換桌面空間。
   - 偏好設定可填「子母畫面網址」，進入時改載入該網址、離開時回到原頁。測試站填 `http://localhost:4546/?pip=1` 會得到它的精簡可互動版，效果等同 Document PiP，而且清單與點選都能用（影片 PiP 只是唯讀畫面）。
   - 可放大縮小：拖曳邊框，或 ⌥⌘=／⌥⌘-（Windows：Ctrl+Alt+=／Ctrl+Alt+-）每次 1.25 倍，右下角不動。尺寸限制在 240×160 點到螢幕可用範圍（最多 2000 點）之間，計算在平台無關的 `scalePipSize`。
   - 離開子母畫面時把當下大小存回偏好設定（`rememberPipSize`），下次進入沿用。
3. **macOS 補上 Document PiP**（2026-11-03 追加）：像 Chrome 一樣由網頁自己開一個可互動的置頂小視窗，主視窗不動。
   - `docpip.js` 在每個頁面的主框架定義 `window.documentPictureInPicture`。`requestWindow({width, height})` 在使用者手勢內同步呼叫 `window.open('about:blank#ba-docpip', …)`，另外提供 `window` 屬性與 `enter` 事件。
   - 原生層在 `createWebViewWithConfiguration` 認出標記網址，用 WebKit 給的 configuration 建一個 WKWebView，放進右下角的 NSPanel 回傳。這個 NSPanel 是浮動層級、跟著切換桌面空間、可調整大小。原頁因此拿到同源的 about:blank，可以直接放元素或 iframe，跟 Chrome 的用法相同。
   - 關閉流程一律走 `closeDocPip`：先在原頁執行 `__baDocPipClosed`，對小視窗觸發 `pagehide`，網頁才來得及把元素搬回原頁；跑完才真的關。使用者按關閉鈕、網頁呼叫 `close()`、WebContent 程序當掉，都走這條。原頁換頁時也會一起關掉。
   - 一次只開一個，再開會先關舊的。
   - 只用公開 API，上架 Mac App Store 的版本也能保留。

## 後果

- 測試站在 macOS 上：
  - 子母畫面按鈕開 Document PiP 小視窗。移除影片 PiP 後已用原生點擊重新驗證：小視窗開啟、內含 iframe，`webkitSupportsPresentationMode('picture-in-picture')` 為 `false`。測試站的影片預覽面板只在沒有 Document PiP 時出現，macOS 不會走到。
  - APP 層級：一個快捷鍵直接進入精簡互動版。
- 子母畫面不再用到私有 API，Developer ID 版與 Mac App Store 版的行為相同，見 [0006](0006-app-store-feasibility.md)。
- 測試站偵測到 Document PiP 後，子母畫面按鈕直接開可互動小視窗（480×400，內含 `/?pip=1` 的 iframe），不再走影片預覽。已用原生點擊驗證以下幾點：
  - 開啟、iframe 內容載入；
  - 網頁按鈕關閉時，`pagehide` 只收到一次；
  - 重開；
  - 原頁換頁時自動關閉；
  - 小視窗在浮動層級（layer 3）。

## 注意事項

- **`document.pictureInPictureEnabled` 會騙人**：macOS WKWebView 回 `true`，但 `video.webkitSupportsPresentationMode('picture-in-picture')` 是 `false`，`requestPictureInPicture()` 丟 `NotSupportedError`。一般 mp4 影片也一樣，不是 MediaStream 才有的問題。打開私有設定 `allowsPictureInPictureMediaPlayback`（預設 0）後，mp4 與 canvas 串流都能進入子母畫面（已實測），但這個設定已移除（決策 1）。
- **使用者手勢在 `await` 之後會失效**：測試站先 `await video.play()` 再 `requestPictureInPicture()`，第二步已經不算使用者手勢（`NotAllowedError`），網頁會改顯示預覽面板讓使用者再點一次。這跟 Safari 行為一致，是網頁端的設計，APP 端無法也不該繞過。網頁要「一次點擊就浮出」，得在 click handler 裡同步呼叫 `requestPictureInPicture()`。
- **合成的 JS `click()` 不算使用者手勢**：自動測試要用原生滑鼠事件，見 [0008](0008-headless-verification.md)。
- **全螢幕時不能切換子母畫面**：`ba_set_floating` 在全螢幕狀態直接嗶一聲回傳失敗，否則視窗層級與 Spaces 行為會錯亂。
- **結束 APP 前要還原視窗大小**：視窗位置有自動儲存（`frameAutosaveName`），在子母畫面中結束會把小視窗存成下次開啟的大小。`appWillTerminate` 會先還原。
- **在子母畫面中直接結束 APP 也會記住大小**：macOS 的 `appWillTerminate` 先呼叫 `goWillTerminate` 存下大小，再還原視窗；順序反過來就量不到子母畫面的尺寸。Windows 尚未處理。
- **Windows 的尺寸單位不同**：macOS 的子母畫面寬高是內容區大小，Windows 是整個視窗外框（含標題列），都以 96 DPI 的點為單位，`GetDpiForWindow` 換算實際像素。
- **WebKit 交給 `createWebViewWithConfiguration` 的網址會把 `#` 編碼成 `%23`**（`about:blank%23ba-docpip`），要解碼後再比對標記；但小視窗裡的 `location.href` 仍是 `about:blank#ba-docpip`，同源存取正常。
- **小視窗拆掉時 WebKit 會自己再送一次 `pagehide`**：`docpip.js` 在小視窗上掛 capture listener，只放行第一次，網頁不會重複處理。
- **`requestWindow` 不能先 `await`**：`javaScriptCanOpenWindowsAutomatically` 是關的，`window.open` 離開使用者手勢就回傳 null，這時 `requestWindow` 會丟 `NotAllowedError`，跟 Chrome 一樣。
- **小視窗自己的換頁比照 iframe**：`decidePolicyForNavigationAction` 把小視窗的 `NavOther` 當成 `NavFrame`，只套名單；被擋下時直接取消，不會把主視窗換成封鎖頁。小視窗裡點連結照一般規則交給預設瀏覽器。
- **按小視窗關閉鈕的路徑沒有自動驗證**：合成點擊只打得到主視窗，關閉鈕走的是同一個 `closeDocPip`。
- **Windows 不注入 `docpip.js`**：WebView2 若原生支援 Document PiP 就直接用，否則網頁退回影片 PiP。
