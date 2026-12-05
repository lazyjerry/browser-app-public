# 任務清單封存：1.0.0（Mac App Store 首次發布）

封存日期：2026-11-04

1.0.0 已在 Mac App Store 發布，本檔保留到發布為止已完成的需求與實作項目。未完成的待辦與「暫緩：Windows」移到 [tasks.md](../tasks.md) 繼續追蹤。

狀態：✅ 完成並驗收　🟡 完成但未實機驗收（Windows 實機驗收見 tasks.md「暫緩：Windows」）

## 需求

| # | 需求 | 狀態 | 說明 |
|---|------|------|------|
| 1 | 單頁輕量瀏覽器，一般網站可用 | ✅ | macOS 以測試站驗收；SPA、表單、重新導向留在 APP 內。[ADR 0001](../adr/0001-tech-stack.md) |
| 2 | 換頁或多頁面開啟預設瀏覽器 | ✅（macOS）🟡（Windows） | 跨網站連結、`target=_blank`、手勢內 `window.open` 交出去；非手勢 `window.open` 擋掉。[ADR 0002](../adr/0002-navigation-policy.md) |
| 3 | 子母畫面 | ✅（macOS）🟡（Windows） | Document PiP 可互動小視窗＋APP 層級浮動視窗（macOS 已移除網頁影片 PiP），可拖曳或快捷鍵放大縮小、記住大小；搭配 `?pip=1` 精簡版。[ADR 0003](../adr/0003-picture-in-picture.md) |
| 4 | 偏好設定首頁網址，下次開啟載入 | ✅ | 另可設換頁政策、子母畫面網址與大小、開啟時的視窗。[ADR 0005](../adr/0005-local-server-security.md) |
| 5 | 以 `http://localhost:4546` 測試 | ✅ | 預設首頁即此網址；網頁的子母畫面按鈕已用原生點擊驗收。 |
| 6 | 網頁無法使用時顯示 three.js 離線時鐘 | ✅ | 閘門頁探測＋每 10 秒重試。[ADR 0004](../adr/0004-offline-gate-three-clock.md) |
| 7 | 評估上架 Apple App Store | ✅ | 改造後可行，建議先走 Developer ID＋公證。[ADR 0006](../adr/0006-app-store-feasibility.md) |
| 8 | 開啟時預設滿版，可在偏好設定調整 | ✅（macOS）🟡（Windows） | [ADR 0009](../adr/0009-startup-window.md) |
| 9 | 上架評估文件與任務 | ✅ | [上架評估](../app-store-evaluation.md)；任務見下方「上架 Mac App Store」 |
| 10 | 深色模式，可設定或自動 | ✅（macOS）🟡（Windows） | macOS 外部網頁也跟著切換；Windows 網頁跟隨系統。[ADR 0010](../adr/0010-dark-mode.md) |
| 11 | 確認是否記住 cookie | ✅（macOS）🟡（Windows） | 有期限的 cookie 與 localStorage 重開後保留，session cookie 清除。[ADR 0011](../adr/0011-cookies-website-data.md) |
| 12 | 網域白名單與黑名單，支援 `*`、`**` 比對網域、路徑、query string | ✅（macOS）🟡（Windows） | 本機三網域與真實網站驗證；Windows 只能載入後補查。[ADR 0012](../adr/0012-url-lists.md) |
| 13 | 子母畫面改成像 Chrome 的可互動小視窗（Document PiP） | ✅（macOS）🟡（Windows） | macOS 用 `docpip.js`＋原生 NSPanel 補上；Windows 看 WebView2 是否原生支援。[ADR 0003](../adr/0003-picture-in-picture.md) |
| 14 | 視窗置頂開關，不被其他 APP 覆蓋 | ✅（macOS）🟡（Windows） | 設定頁勾選、macOS「視窗」選單切換，存檔即套用。[ADR 0013](../adr/0013-always-on-top.md) |
| 15 | 確認網站開啟通知時是否有 APP 通知 | ✅（macOS）🟡（Windows） | macOS 原本一律拒絕，已補 `notify.js`＋`UNUserNotificationCenter` 橋接；Windows 待實機確認。[ADR 0014](../adr/0014-web-notifications.md) |

## 實作項目

- ✅ 共用導覽判斷 `decideNavigation`、`externalAllowed` 與單元測試
- ✅ 偏好設定儲存（原子寫入、正規化）與設定頁
- ✅ 本機伺服器（隨機埠、token、Host 檢查）
- ✅ 離線閘門頁與 three.js 時鐘（three 0.170.0 內嵌，`scripts/fetch-three.sh` 驗雜湊）
- ✅ macOS 原生層：選單、導覽／新視窗政策、JS 對話框、檔案選擇、下載交出、WebContent 當掉自動重載、浮動視窗
- ✅ 移除 macOS 影片 PiP 的私有偏好 `allowsPictureInPictureMediaPlayback`，測試站子母畫面改走 Document PiP（已用原生點擊驗證）
- ✅ macOS 自建 WKWebView 層（`ba_create` 等）取代 webview_go；最低 macOS 13.0，`scripts/build-mac.sh` 以 `MIN_MACOS` 同時設定 minos 與 Info.plist（[ADR 0015](../adr/0015-own-wkwebview-layer.md)）
- ✅ 子母畫面放大縮小（⌥⌘=／⌥⌘-、拖曳邊框）與記住大小
- ✅ 開啟時滿版／一般視窗
- 🟡 Windows：`bridge.js` 導覽與快捷鍵、浮動視窗、最大化、WebView2 資料夾與缺 Runtime 提示（只確認交叉編譯）
- ✅ 建置腳本：`scripts/build-mac.sh`（universal、ad-hoc／Developer ID 簽章）、`scripts/build-windows.sh`、`scripts/check.sh`
- ✅ 本機安裝腳本 `scripts/install-mac.sh`（已裝到 `/Applications` 並確認可啟動）
- ✅ 公證腳本 `scripts/notarize-mac.sh`：Developer ID 簽章、送公證、staple、Gatekeeper 檢查、輸出散布用 zip；第一次公證已通過，產出 `dist/macos/Localcove-<版本>.zip`
- ✅ 設定精靈 `scripts/setup-notarization.sh`：選 team、Xcode 建 Developer ID 憑證、App 專用密碼、`notarytool store-credentials`、送第一次公證（已實際走完）
- ✅ 打包素材：`packaging/Info.plist`、`entitlements.plist`（Developer ID 與 MAS 共用，含沙盒）、`PrivacyInfo.xcprivacy`
- ✅ debug 驗收掛鉤（[ADR 0008](../adr/0008-headless-verification.md)）
- ✅ 深色模式：`theme` 設定、`/theme.js`、macOS `NSApp.appearance`、Windows 標題列、存檔即套用
- ✅ 網址名單：`urlrules.go` 規則解析與單元測試、封鎖頁 `web/blocked.html`、設定頁名單欄位、存檔時擋下首頁被封鎖的設定
- 🟡 Windows 名單補查（`bridge.js` 的 `__baCheck`）與深色標題列（只確認交叉編譯）
- ✅ macOS Document PiP：`docpip.js` 注入、`createWebViewWithConfiguration` 認標記開 NSPanel、`closeDocPip` 關閉流程
- ✅ 視窗置頂：`alwaysOnTop` 設定、設定頁勾選框、macOS 選單與 `NSFloatingWindowLevel`、跟子母畫面的層級還原
- 🟡 Windows 視窗置頂（`SetWindowPos` TOPMOST，只確認交叉編譯）
- 🟡 APP 圖示：`scripts/makeicon` 以程式繪製、`scripts/make-icons.sh` 產 `packaging/icon/AppIcon.icns`、`AppIcon-1024.png` 與 `rsrc_windows_<arch>.syso`；Windows 視窗 `IconId: 1`（已確認 bundle 與 exe 內含圖示，未目視 Dock、工作列）
- ✅ macOS 網頁通知橋接：`notify.js` 注入、`baNotify` 訊息、APP 詢問 sheet 與系統授權、`UNUserNotificationCenter` 發通知與點擊回前景、`notifications` 設定與設定頁「網站通知」
- ✅ macOS 在子母畫面中直接結束 APP 也記住拖曳後的大小（`appWillTerminate` 先呼叫 `goWillTerminate`）
- ✅ macOS 偏好設定「清除網站資料」：`/api/clear-data`、`WKWebsiteDataStore` 清除全部類型，清完才回應（[ADR 0011](../adr/0011-cookies-website-data.md)）

## 上架 Mac App Store

細節與理由見 [上架評估](../app-store-evaluation.md)。

- ✅ 決定上架（Developer ID＋公證已完成，MAS 與 Developer ID 用同一個建置）
- ✅ MAS 簽章與上傳：已跑過 `scripts/setup-mas.sh`，憑證與描述檔已建立，1.0.0（建置 1）已上傳並掛到版本上
  - `scripts/mas-signing.sh`：用 App Store Connect API 建 App ID、Apple Distribution 與 Mac Installer Distribution 憑證、Mac App Store 描述檔
  - `scripts/package-mas.sh`：同一份執行檔換 MAS 簽章（嵌描述檔、entitlements 加 application-identifier 與 team-identifier）、產生 .pkg、`--upload` 時用 altool 上傳
  - 手動：建立 Admin 角色的 API 金鑰、在 App Store Connect 建立 APP 紀錄（API 不能新建 APP）
- ✅ 自建 WKWebView 層取代 webview_go，執行檔已無私有 API；Developer ID 與 MAS 用同一個建置（[ADR 0015](../adr/0015-own-wkwebview-layer.md)）
- ✅ 開沙盒（`packaging/entitlements.plist`，Developer ID 版也套用）：本機 ad-hoc 沙盒下已驗證本機伺服器、閘門頁、設定頁、換頁分流、Document PiP、子母畫面記住大小、清除網站資料，設定檔寫在沙盒容器；`scripts/verify-sandbox.sh` 已驗證（2026-11-04）：真的開預設瀏覽器、選檔後讀取、相機與麥克風、網頁通知（含點通知回到 APP）
- ✅ 送審前檢查 `scripts/preflight-mac.sh`：私有設定字串、各架構 minos、Info.plist 必要欄位、隱私清單、1024 圖示、簽章與沙盒；`notarize-mac.sh` 送公證前也會先跑
- ✅ Info.plist 有 `LSApplicationCategoryType`（productivity）、`ITSAppUsesNonExemptEncryption`（NO）
- ✅ 加入 `PrivacyInfo.xcprivacy`（不追蹤、不收集；宣告 Go 執行環境與視窗位置用到的 FileTimestamp、SystemBootTime、UserDefaults）。Mac 是否強制要求查不到明確說法，先放著以免被擋
- ✅ APP 圖示（`packaging/icon/AppIcon.icns`，含 1024×1024）
- ✅ 行銷、隱私權政策、支援網址：Cloudflare Pages 專案 `localcove`，原始檔在 `site/`，`scripts/deploy-site.sh` 部署
  - 行銷網址 https://localcove.jlab-app.cloud/
  - 隱私權政策 https://localcove.jlab-app.cloud/privacy/
  - 支援 https://localcove.jlab-app.cloud/support/
- ✅ 上架資料用 `scripts/asc-metadata.sh` 從 `packaging/appstore/` 寫入：中英文名稱、副標題、描述、關鍵字、宣傳文字、支援與行銷網址、版權、年齡分級（無限制網頁存取：是）、第三方內容（會存取）、免費、全部地區
- ✅ 審查聯絡人、電話與英文審查備註（不需登入帳號）
- ✅ App Privacy 問卷（API 不支援，網頁選 Data Not Collected 並發布）
- ✅ 截圖：`scripts/make-screenshots.sh` 產生 2880×1800（主畫面、子母畫面、離線時鐘、偏好設定，中英文說明各一組），`scripts/asc-screenshots.sh` 上傳
- ✅ 送審：App Privacy 問卷在網頁發布後，以 `scripts/asc-submit.sh --yes` 送審；1.0.0 已通過並發布
- ✅ 建置 2（1.0.0）上傳並掛上版本，送審前檢查全部通過；`asc-submit.sh --build N` 會等建置處理完再掛上
- ✅ 偏好設定「功能測試」：開啟 `web/diagnostics.html`，手動檢查沙盒相關功能（剪貼簿測試會覆寫剪貼簿）
