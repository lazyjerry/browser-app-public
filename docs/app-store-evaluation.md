# Mac App Store 上架評估

最後更新：2026-11-03

技術可行性的決策紀錄見 [ADR 0006](adr/0006-app-store-feasibility.md)；本文件整理上架前要補的缺口、審查風險與送審素材，對應任務封存在 [archive/tasks-1.0.0.md](archive/tasks-1.0.0.md) 的「上架 Mac App Store」。

## 結論

- **可以上架，Developer ID 與 MAS 用同一個建置**（[ADR 0015](adr/0015-own-wkwebview-layer.md)）：私有 API 已全部拿掉，沙盒也已開，剩 MAS 簽章與上傳。
- **審查主要風險是 4.2「最低功能」**，中到高。定位為「localhost 網頁的原生隔離視窗」（見〈上架目的與定位〉），資料隔離與操作上的原生價值比「把網站包成 APP」好說明，有助於降低風險。
- **Developer ID＋公證已完成**，已決定上架，沙盒已開，接著建立 MAS 憑證、上傳 TestFlight。

## 上架目的與定位

很多工具是在本機起一個伺服器，再請使用者用瀏覽器開 `http://localhost:<埠>` 或 `http://127.0.0.1:<埠>`，其中最常見的是 AI 工具（本機模型的聊天介面、Agent 控制台、Notebook、影像生成工作台）。這些頁面放著對話、程式碼與 API key，卻和日常上網混在同一個瀏覽器裡，彼此影響。Localcove 提供一個原生、與一般瀏覽器隔離的視窗，專門開這類頁面。AI 工具是促成這個 APP 的使用情境，APP 本身適用任何 localhost 網頁。

### 名稱

| 項目 | 內容 |
|------|------|
| APP 名稱 | Localcove（local ＋ cove：有遮蔽的小海灣，對應「與一般瀏覽器隔開的本機空間」） |
| App Store 名稱 | 英文 `Localcove: Local Web Window`；台灣區 `Localcove：本機網頁專屬視窗` |
| bundle id | `cloud.jlab-app.localcove`（`scripts/build-mac.sh` 的預設值） |

- **選名時查過的撞名**：Homeport 在本機 AI 圈已有多個同名專案（Mac 上聽 `127.0.0.1` 的 MCP server、本機 LLM gateway），不採用；Localcove 在網路、GitHub 都沒有查到同名產品。
- **要和 Cove for Mac 分開**：Mac 上已有工作區管理工具 Cove for Mac，名稱一律連寫成 Localcove，不拆成「Cove」加副標。
- **送審前要確認**：USPTO 與台灣智慧財產局的商標檢索；在 App Store Connect 建立 APP 紀錄以保留名稱。

### 要解決的問題

| 面向 | 混在一般瀏覽器 | Localcove |
|------|----------------|------------|
| 網站資料 | 本機工具和一般網站共用 cookie、localStorage、快取；清瀏覽器資料會把工具一起登出 | 網站資料依 bundle id 獨立存放，與 Safari、Chrome 互不相通（[ADR 0011](adr/0011-cookies-website-data.md)）；MAS 版另有 App Sandbox，只寫自己的容器 |
| 擴充功能 | 有「讀取所有網站」權限的擴充功能也讀得到工具頁面 | 不載入瀏覽器擴充功能 |
| 歷史紀錄 | 帶 token 的本機網址留在歷史紀錄，可能隨瀏覽器帳號同步到雲端 | 不寫進一般瀏覽器的歷史紀錄 |
| 外部連結 | 工具頁面裡的連結在同一個瀏覽器開，和工作分頁混在一起 | 跨網站連結與新視窗交給預設瀏覽器，APP 視窗只留在工具本身（[ADR 0002](adr/0002-navigation-policy.md)）；白名單可把 APP 鎖在本機位址 |
| 設定頁 | — | APP 自己的設定頁只聽 `127.0.0.1`、帶隨機 token，外部網站讀不到也改不了（[ADR 0005](adr/0005-local-server-security.md)） |
| 切換與監看 | 工具分頁埋在一排分頁裡，關錯就中斷 | 獨立視窗與 Dock 圖示，⌘Tab 直接切換；子母畫面與視窗置頂，邊做事邊看 Agent 進度 |
| 工具還沒啟動 | 瀏覽器顯示錯誤頁，要手動重新整理 | 顯示離線時鐘，每 10 秒重試，伺服器起來後自動回到工具頁面 |

### 文案不要宣稱的事

- **APP 內的本機工具彼此不隔離**：cookie 不分埠號，`localhost:4546` 與 `localhost:4600` 共用（[ADR 0011](adr/0011-cookies-website-data.md)）。只說「與一般瀏覽器隔離」，不說「每個工具各自隔離」。
- **不是「更安全的瀏覽器」**：APP 不過濾內容、不擋惡意網站，名單只比對網址。
- **沒有網頁影片的系統子母畫面**：文案的「子母畫面」指 APP 層級子母畫面與 Document PiP。
- **不寫第三方 AI 產品名稱**：避免商標問題（準則 5.2），一律用「本機 AI 工具」泛稱。
- **不寫成 AI 專用 APP**：AI 工具只當主要使用情境舉例，定位講「localhost 網頁」。

### App Store 文案草稿

**副標題**（30 字元內）：localhost 工具與日常瀏覽分開

**宣傳文字**（170 字元內）：把 localhost 上的網頁工具（例如本機 AI 工具）搬出瀏覽器：獨立的網站資料、不載入擴充功能、連結自動交給預設瀏覽器，搭配子母畫面與視窗置頂，邊工作邊盯著 Agent 跑。

**關鍵字**（100 字元內）：localhost,127.0.0.1,AI,本機,隔離,瀏覽器,子母畫面,置頂,開發者,Agent,LLM

**描述**：

> 越來越多工具會在你的 Mac 上啟動本機伺服器，再請你用瀏覽器打開 localhost 或 127.0.0.1：AI 聊天介面、Agent 控制台、Notebook，還有你正在開發的網站。這些頁面上有你的對話、程式碼與 API 金鑰，卻和日常上網擠在同一個瀏覽器裡。
>
> Localcove 為這些本機頁面提供一個原生、隔離的視窗。
>
> 隔離：資料各歸各位
> • 獨立的 Cookie 與網站資料，與 Safari、Chrome 互不相通；清除瀏覽器資料不會把工具登出
> • 不載入瀏覽器擴充功能
> • 本機網址不會寫進一般瀏覽器的歷史紀錄
> • 在 App Sandbox 中執行，只存取自己的資料
> • 網址白名單、黑名單，可以把視窗鎖在本機位址
>
> 順手：工具留在原地
> • 跨網站的連結與新視窗自動交給預設瀏覽器，工具頁面不會被換掉
> • 獨立視窗與 Dock 圖示，用 ⌘Tab 直接切換，不必在一排分頁裡找
> • 子母畫面與視窗置頂：縮到螢幕角落，邊寫程式邊看 Agent 進度
> • 工具還沒啟動時顯示離線時鐘，每 10 秒自動重試，伺服器一起來就回到工具頁面
>
> 貼近 macOS
> • 深色模式跟隨系統
> • 鍵盤快捷鍵：重新載入、回首頁、在預設瀏覽器開啟目前頁面、切換子母畫面
>
> Localcove 本身不收集任何資料；頁面內容來自你設定的網址。

**截圖順序**：第一張放本機 AI 工具在 APP 視窗內的畫面，第二張放子母畫面縮在角落、背景是編輯器，之後才是偏好設定的名單、離線時鐘、深色模式。

### 審查備註草稿（App Review Notes）

審查人員看英文，送審時貼這段，`<測試用網址>` 換成實際可連線的測試站：

> Localcove is a dedicated window for web-based tools that run on the user's own Mac and are opened at http://localhost or http://127.0.0.1 (most often local AI tools such as model chat interfaces, agent dashboards and notebooks). Running these pages in a separate native app keeps their cookies, storage and history apart from the user's everyday browser, keeps browser extensions away from them, and hands every off-site link and new window to the default browser.
>
> Native features: picture-in-picture window mode and always-on-top for monitoring long-running tasks, an offline screen that retries automatically until the local server starts, allow/block URL lists, dark mode, and keyboard shortcuts.
>
> Why plain HTTP is allowed (NSAllowsArbitraryLoadsInWebContent): local web tools serve their pages over http on localhost.
>
> How to test:
> 1. Launch the app. Without a local server running, the offline clock appears and retries every 10 seconds.
> 2. Open Preferences (⌘,), set the home URL to <測試用網址>, and save. The page loads in the app window.
> 3. Click a link to another site: it opens in the default browser, and the app window stays on the tool.
> 4. Press ⇧⌘P to enter picture-in-picture mode; the window shrinks to the corner and stays on top.

## 上架缺口

| # | 項目 | 現況 | 要做的事 | 工作量 |
|---|------|------|----------|--------|
| 1 | 私有 API | 已解決：自建 WKWebView 層取代 webview_go，執行檔掃不到私有 KVC（[ADR 0015](adr/0015-own-wkwebview-layer.md)） | 送審前再掃一次執行檔 | — |
| 2 | App Sandbox | 已開：`packaging/entitlements.plist`，Developer ID 版也套用；本機沙盒下主要功能已驗證 | TestFlight 驗證檔案上傳、相機與麥克風、網頁通知 | 小 |
| 3 | 簽章與上傳 | Developer ID＋公證已完成；MAS 用 `scripts/setup-mas.sh` 一次設定（憑證、描述檔走 App Store Connect API），`scripts/package-mas.sh --upload` 打包上傳 | 建立 API 金鑰與 APP 紀錄（只能在網頁做），跑一次精靈 | 小（需帳號） |
| 4 | APP 圖示 | 已完成：`packaging/icon/AppIcon.icns` 與 `AppIcon-1024.png` | — | — |
| 5 | Info.plist | 已補 `LSApplicationCategoryType`、`ITSAppUsesNonExemptEncryption`（NO） | 每次上傳遞增 `CFBundleVersion` | — |
| 6 | 隱私 | 隱私權政策已上線：https://localcove.jlab-app.cloud/privacy/ | 填 App Privacy 問卷（APP 本身不收集資料） | 小 |
| 7 | 隱私清單 | 已加入 `PrivacyInfo.xcprivacy`（FileTimestamp C617.1、SystemBootTime 35F9.1、UserDefaults CA92.1） | 送審若有 ITMS-91053 再補理由代碼 | — |
| 8 | 審查說明 | 有草稿 | 用〈上架目的與定位〉的審查備註草稿，補上測試用網址 | 小 |

## 新功能對上架的影響

- **深色模式**：符合 macOS 人機介面指南，審查加分，沒有風險。
- **網址白／黑名單**：
  - 可當作 4.2 的「原生價值」說明：家長或企業可以把 APP 鎖在指定網站。
  - 年齡分級：使用者能自由輸入網址，問卷的「不受限制的網頁存取」仍要勾選，會落在最高年齡分級。除非 MAS 版改成名單由管理者預先設定、使用者不能修改，否則白名單不改變分級。
- **Cookie 與網站資料**：開沙盒後資料搬進 `~/Library/Containers/<bundle id>/`，功能不受影響；從 Developer ID 版改裝 MAS 版時登入狀態不會帶過去（[ADR 0011](adr/0011-cookies-website-data.md)）。
- **Document PiP**：只用 `window.open` 與 WKUIDelegate 的公開 API，MAS 版可以保留，也補上了影片 PiP 移除後的缺口（[ADR 0003](adr/0003-picture-in-picture.md)）。
- **視窗置頂**：只改視窗層級，沒有風險（[ADR 0013](adr/0013-always-on-top.md)）。
- **網頁通知**：macOS 以 `UNUserNotificationCenter` 橋接，是公開 API，不需額外 entitlement；審查說明要交代通知來自使用者自訂的網站，且每個網站都先經使用者允許（[ADR 0014](adr/0014-web-notifications.md)）。

## 審查風險

| 準則 | 風險 | 對策 |
|------|------|------|
| 2.5.1 只能用公開 API | 高（現況必退） | 缺口 1，送審前用 `nm`、`strings` 掃執行檔確認沒有私有 selector 與 KVC key |
| 4.2 最低功能 | 中到高 | 以「localhost 網頁的隔離視窗」定位撰寫說明，截圖強調資料隔離、子母畫面、名單控管、離線時鐘；不要用「把某個網站包成 APP」的說法 |
| 5.1.1 隱私 | 低 | 隱私權政策網址、問卷誠實填寫「不收集」 |
| 2.4.5 Mac 專屬 | 低 | 沙盒內只寫自己的容器；不要求不必要的 entitlement |

## App Store Connect 素材

- 截圖：16:10，至少一張，可用 1280×800、1440×900、2560×1600、2880×1800；建議放「網站畫面」「子母畫面」「偏好設定的名單」「離線時鐘」「深色模式」。
- 分類：工具程式（Utilities）或生產力工具（Productivity）。
- 支援網址 https://localcove.jlab-app.cloud/support/、行銷網址 https://localcove.jlab-app.cloud/、隱私權政策網址 https://localcove.jlab-app.cloud/privacy/（原始檔在 `site/`，用 `scripts/deploy-site.sh` 部署）。
- 版權與聯絡資訊、審查用聯絡人。

## 成本

| 項目 | 費用 |
|------|------|
| Apple Developer Program | 每年 US$99（Developer ID 與 MAS 共用同一個帳號） |
| 改造工時 | 缺口 1、2 為主，約數天；其餘多為填表與素材 |

## Developer ID 與 Mac App Store 比較

| | Developer ID＋公證 | Mac App Store |
|---|---|---|
| 程式 | 同一個建置（含沙盒） | 同一個建置（含沙盒） |
| Document PiP、APP 層級子母畫面 | 保留 | 保留 |
| 審查 | 只有自動公證 | 人工審查，有 4.2 退件風險 |
| 散布 | 自己提供下載、自己處理更新 | App Store 下載與自動更新 |
| 使用者信任 | Gatekeeper 放行 | 最高 |
