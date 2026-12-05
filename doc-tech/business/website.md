---
title: 產品官網
updated: 2026-12-05
sources:
  - site/
  - scripts/update-site-content.sh
  - scripts/render-site-share-image.py
  - scripts/test-site.sh
  - scripts/test-site.py
  - scripts/deploy-site.sh
adr: []
---

# 產品官網

Localcove 的靜態官網（`https://localcove.jlab-app.cloud/`），提供行銷首頁、下載頁、隱私權政策與支援頁，後兩者的網址同時是 App Store Connect 上架資料必填的隱私權政策網址與支援網址。網站部署在 Cloudflare Pages 專案 `localcove`。開發者以腳本重產內容、在本機驗證、再部署。

## 觸發情境

- 改網站文案或樣式：修改 `scripts/update-site-content.sh` 後執行，重產整個 `site/`。
- 本機驗證：`scripts/test-site.sh`。
- 上線：`scripts/deploy-site.sh`。

## 流程

### 重產內容（update-site-content.sh）

1. 建立 `site/assets`、`site/privacy`、`site/support`、`site/download`。缺 `site/assets/icon.png`（網站圖示）或 `site/jerry.png`（標記圖）就結束碼 1，這兩張不由腳本產生。
2. 刪掉舊名稱的資產：`style.css`、`style-20261104.css`、`language-tabs.js`、`language-tabs-20261104.js`。
3. 以 heredoc 寫出共用樣式 `site/assets/style-20261205-2.css` 與共用腳本 `site/assets/site-20261104.js`。
4. 執行 `render-site-share-image.py site/assets/icon.png site/assets/localcove-share.png`：用 Playwright 把圖示排進固定版面，輸出 1080×1350 的分享圖。
5. 寫出 `site/index.html`、`site/download/index.html`、`site/privacy/index.html`、`site/support/index.html`、`site/404.html`、`site/_headers`、`site/_redirects`。

### 本機驗證（test-site.sh、test-site.py）

1. 靜態檢查：`jerry.png` 為 128×128、`icon.png` 為 256×256、分享圖為 1080×1350。五個頁面各自剛好引用一次標記圖、`style-20261205-2.css` 與 `site-20261104.js`。
2. 以 `rg --pcre2` 確認 HTML 除了共用腳本沒有其他 `<script>`；舊名稱資產不得存在；`node --check` 檢查共用腳本語法。
3. 在 `127.0.0.1:4173` 起 `python3 -m http.server` 服務 `site/`，就緒後執行 `test-site.py`。
4. `test-site.py` 以 Playwright Chromium，對寬版（1440×900）與手機版（375×667）、中文與英文，逐頁檢查 `/`、`/download/`、`/privacy/`、`/support/`：
   - 回應 200，語言狀態正確（`lang`、分頁、只有一個可見面板與一個可見 `h1`），標題與 `data-title-*` 一致。
   - 語言分頁樣式正確，有標記圖，沒有水平溢出、重複 id 或 console error。
   - 首頁手機版主視覺高度比例不超過 0.34；首頁的下載 CTA 是指向 `/download/` 的連結，分享對話框能開關；下載頁的 DMG 按鈕連到 GitHub Release 的 DMG。
   - 每頁都要能手動切換語言，並截圖存到 `/tmp/localcove-site-screenshots/`。
5. 另外驗證：`?lang=` 參數優先於瀏覽器語系、鍵盤切換語言、不存在的路徑回 404、`/404.html` 標題正確、首頁所有站內連結都回 200。

### 部署（deploy-site.sh）

1. 有 `wrangler` 就直接用，否則改用 `npx --yes wrangler`。執行 `pages deploy site --project-name <專案> --branch main --commit-dirty=true`。
2. 部署後檢查正式網址：`/`、`/download/`、`/privacy/`、`/support/` 都要 200；`/privacy`、`/privacy-policy` 的 `Location` 都要以 `/privacy/` 結尾。任一項不符，結束碼 1。

## 業務規則

- `site/` 是 `update-site-content.sh` 的產物：直接改 `site/` 下的 HTML、CSS、JS、`_headers`、`_redirects`，下次執行就會被覆蓋，要改腳本裡的 heredoc。
- 資產檔名帶日期（`style-20261205-2.css`、`site-20261104.js`）是快取破除用的版本號：內容一改就換新檔名，瀏覽器與 CDN 不會沿用舊快取。換名時要一起更新腳本的輸出路徑、所有頁面的引用、腳本開頭的 `rm -f` 清單，以及 `test-site.sh` 的檢查字串與舊檔名清單。
- 語言切換（`site-20261104.js`）：網址有 `?lang=zh-Hant` 或 `?lang=en` 時照參數；否則瀏覽器語系有 `zh` 開頭就顯示中文，其餘英文。切換時同步改 `html lang`、頁面標題與描述，並在站內連結補上 `lang` 參數（標了 `data-language-static` 的不改）。
- 分享：首頁「分享」開對話框才載入分享圖。瀏覽器支援檔案分享（`navigator.canShare`）時才顯示原生分享按鈕，另有下載圖片連結。
- 首頁順序：KV（hero）→「使用旅程」→ 核心功能 → 隱私與規格 → 下載。使用旅程用第二人稱、一天五個時間點（設定首頁、離線時鐘、換頁分流、子母畫面、網頁通知）串起主要流程；改功能行為時要一併檢查旅程文案還對不對。
- 下載走 App Store 外的 Developer ID 版本：首頁 hero 與頁尾的「免費下載」連到 `/download/`；下載頁的 DMG 按鈕直接連 public repo `lazyjerry/browser-app-public` 的 GitHub Release 附件，「所有版本」連 Releases 列表。發新版時要改 `update-site-content.sh` 下載頁的版本號、DMG 連結、檔案大小與 SHA-256，以及 `test-site.py` 的 `DMG_URL`。Mac App Store 上架後再決定是否在下載頁加 App Store 連結。
- `_headers` 對全站加上 `nosniff`、`X-Frame-Options: DENY`、`Referrer-Policy` 與只允許同源資源的 CSP（`frame-ancestors 'none'`、`form-action 'none'`）；所以頁面只能載入共用腳本，不能有行內腳本或外部資源。
- `_redirects` 把 `/privacy-policy`、`/privacy-policy/`、`/privacy.html` 以 301 轉到 `/privacy/`，`/support.html` 轉到 `/support/`；正式網址是有結尾斜線的版本。
- `/privacy/`、`/support/` 與首頁網址寫在 `packaging/appstore/settings.json`，也是 `setup-mas.sh` 提示填寫的網址，路徑不能隨意改（見 [Mac App Store 上架](app-store.md)）。
- 每頁底部都有 1×1 的 `/jerry.png` 標記圖；`404.html` 帶 `noindex`。

## 例外與平台差異

- Cloudflare Web Analytics 的 beacon 會被 CSP 擋下；`test-site.py` 只在 `SITE_URL` 是 https 時忽略這則 console error。
- 本機 `http.server` 不會以 `404.html` 回應不存在的路徑，所以測試只驗 404 狀態碼，另外直接開 `/404.html` 驗內容；正式環境由 Cloudflare Pages 回 `404.html`。
- `test-site.sh` 需要 `sips`（macOS）、`rg`、`node`、`python3` 與 Python Playwright；`update-site-content.sh` 也需要 Playwright 產分享圖。
- 部署前要先 `wrangler login`。登入的 Cloudflare 帳號不只一個時，wrangler 在非互動模式不會自己選，要用環境變數 `CLOUDFLARE_ACCOUNT_ID` 指定 Pages 專案 `localcove` 所在的帳號。CDN 更新可能要幾秒，部署後檢查失敗可稍後重跑檢查。

## 相關設定

| 設定欄位 | 作用 | 預設 |
|---|---|---|
| `PAGES_PROJECT` | Cloudflare Pages 專案名稱 | `localcove` |
| `SITE_URL` | `deploy-site.sh` 部署後檢查的網址；`test-site.py` 測試的網址 | `https://localcove.jlab-app.cloud`；`http://127.0.0.1:4173` |
| `site/_headers` | 全站安全標頭與 CSP | — |
| `site/_redirects` | 隱私權政策與支援頁的別名轉址 | — |
| `?lang=` | 指定頁面語言，`zh-Hant` 或 `en` | 依瀏覽器語系 |

## 相關程式

| 位置 | 角色 |
|---|---|
| `scripts/update-site-content.sh` | 重產整個 `site/` |
| `scripts/render-site-share-image.py` 的 `main` | 產生分享圖 |
| `site/assets/site-20261104.js` 的 `selectLanguage`、`languageHref`、`prepareShareFile` | 語言切換、站內連結補參數、分享檔準備 |
| `scripts/test-site.sh` | 靜態檢查並起本機伺服器 |
| `scripts/test-site.py` 的 `assert_page`、`assert_manual_switch`、`assert_marketing_actions` | 瀏覽器端版面與路由驗證 |
| `scripts/deploy-site.sh` | 部署到 Cloudflare Pages 並檢查正式網址 |
| `site/index.html`、`site/download/index.html`、`site/privacy/index.html`、`site/support/index.html`、`site/404.html` | 首頁、下載、隱私權政策、支援、找不到頁面 |
