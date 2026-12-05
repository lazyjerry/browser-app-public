---
title: Mac App Store 上架
updated: 2026-11-11
sources:
  - scripts/setup-mas.sh
  - scripts/mas-signing.sh
  - scripts/package-mas.sh
  - scripts/asc-metadata.sh
  - scripts/asc-screenshots.sh
  - scripts/make-screenshots.sh
  - scripts/asc-submit.sh
  - scripts/verify-sandbox.sh
  - scripts/verify-sandbox/
  - scripts/lib/asc-api.sh
  - scripts/lib/window-id.swift
  - packaging/appstore/
adr:
  - docs/adr/0006-app-store-feasibility.md
  - docs/adr/0008-headless-verification.md
---

# Mac App Store 上架

開發者把 Localcove 送上 Mac App Store（MAS）：建立簽章素材、打包上傳 `.pkg`、寫入上架資料與截圖、驗收沙盒功能，最後送審或撤回。除了 API 金鑰、APP 紀錄、App Privacy 問卷要在網頁做，其餘都透過 App Store Connect API 由腳本完成，可重複執行。建置本身沿用 [建置與 App Store 外散布](build-distribution.md) 的 `build-mac.sh` 與 `preflight-mac.sh`。

## 觸發情境

- 第一次上架：`scripts/setup-mas.sh`（互動精靈）。
- 每次上傳建置：`VERSION=<版本> BUILD_NUMBER=<更大的號碼> scripts/package-mas.sh --upload`。
- 改了 `packaging/appstore/` 的文字：`scripts/asc-metadata.sh`；出新版：先改各語系 `whats_new.txt`，再 `asc-metadata.sh --version <版本>`。
- 更新截圖：`scripts/make-screenshots.sh` 後 `scripts/asc-screenshots.sh`。
- 送審前驗收：`scripts/verify-sandbox.sh`；送審：`scripts/asc-submit.sh [--build N]`；換掉審查中的版本：`asc-submit.sh --withdraw`。

## 流程

### 一次性準備（setup-mas.sh）

1. API 金鑰：引導在 App Store Connect 建立角色為 Admin 的團隊金鑰，`.p8` 放到 `~/.appstoreconnect/private_keys/AuthKey_<Key ID>.p8`。輸入 Key ID 與 Issuer ID 後以 `mas-signing.sh --status` 驗證（結束碼 0 或 2 都算金鑰可用），通過才寫進 `.env` 的 `ASC_API_KEY`、`ASC_API_ISSUER`。
2. 確認後執行 `mas-signing.sh`，失敗可修正後重跑。
3. `--status` 查不到 APP 紀錄時，引導在網頁 New App（API 不能新建 APP），並提示隱私權政策、支援、行銷網址（見 [產品官網](website.md)）。
4. 詢問版本號與建置號碼，執行 `package-mas.sh --upload`。

### 簽章素材（mas-signing.sh）

1. `--status`：只驗金鑰與 APP 紀錄；金鑰不能用結束碼 1，沒有 APP 紀錄結束碼 2。
2. App ID：沒有就建立（平台 `MAC_OS`）；平台不是 `MAC_OS` 或 `UNIVERSAL` 就結束。Team ID 取自 App ID 的 `seedId`。
3. `ensure_cert` 分別處理 Apple Distribution 與 Mac Installer Distribution：鑰匙圈有該 team 的身分、且序號仍在帳號上就沿用。否則在暫存目錄產 RSA 2048 私鑰與 CSR，經 API 建憑證，用系統的 `/usr/bin/openssl`（LibreSSL）打包 p12 匯入登入鑰匙圈，並授權 `codesign`、`productbuild`、`productsign`。私鑰隨暫存目錄刪除。
4. 描述檔「Localcove Mac App Store」：已有 `MAC_APP_STORE`、`ACTIVE`、綁同一 App ID 與該張憑證的就沿用；否則刪掉同名失效的再建立。本機同名舊檔先刪，新檔存成 Xcode Provisioning Profiles 目錄下的 `<uuid>.provisionprofile`。

### 打包上傳（package-mas.sh）

1. 描述檔：沒給 `--profile` 時，在 Xcode 的描述檔目錄找符合 `is_mas_profile` 的檔案（平台 OSX、沒有裝置清單、App ID 等於 `<TEAMID>.<BUNDLE_ID>`、未過期），必須剛好一份。
2. 簽章身分：`find_identity` 在該 team 找唯一一張 Apple Distribution（APP）與 Mac Installer Distribution（pkg），找到多張要用參數指定。
3. 加 `--upload` 時先確認上傳認證（建置前就檢查）：有 `ASC_API_KEY` 就要 `ASC_API_ISSUER`；否則要 `ASC_USERNAME`，密碼取自鑰匙圈項目。
4. 除非 `--skip-build`，執行 `build-mac.sh --universal`；確認成品是 universal 且 bundle id 等於 `BUNDLE_ID`。
5. 複製到 `dist/mas/Localcove.app`、嵌入描述檔。以 `packaging/entitlements.plist` 為底臨時加上 `com.apple.application-identifier` 與 `com.apple.developer.team-identifier` 重新簽章，再跑 `preflight-mac.sh`。
6. `productbuild` 產生 `dist/mas/Localcove-<版本>-<建置>.pkg` 並驗 pkg 簽章。沒加 `--upload` 到此結束（可改用 Transporter 上傳）；有加則 `altool --validate-app` 後 `--upload-app`。

### 上架資料（asc-metadata.sh）

1. 先檢查各語系文字長度，超過上限就停，不送到一半才被 API 擋。
2. 找可編輯的 macOS 版本（`PREPARE_FOR_SUBMISSION`、各種被拒狀態、`INVALID_BINARY`、`WAITING_FOR_REVIEW`）。有編輯中版本、但 `--version` 不同時：審查中的要先撤回，否則直接改版本號。沒有編輯中版本時，`--version` 會建立新版本，沒給就結束。
3. 找可編輯的 APP 資訊，要等版本存在後才找得到。`--show` 只印目前內容後結束。
4. 依序寫入：第三方內容聲明；各語系名稱、副標題、隱私權政策網址；年齡分級問卷；版權；各語系描述、關鍵字、宣傳文字、新功能、支援與行銷網址；審查聯絡人與備註；價格；上架地區。語系資料由 `upsert_loc` 處理，已存在就 PATCH，沒有就建立。

### 截圖（make-screenshots.sh、asc-screenshots.sh）

1. `make-screenshots.sh` 以 `BUNDLE_ID=cloud.jlab-app.localcove.shots` 建置，設定與網站資料落在另一個沙盒容器，不碰正式版。編譯 `scripts/lib/window-id.swift`，在 `127.0.0.1:4599` 起靜態伺服器提供 `packaging/appstore/screenshots/demo/`。
2. 第一次先空跑 APP 建立容器。每個場景先寫 `config.json`、清掉記住的視窗位置，再以 `BROWSER_APP_DEBUG=1`、`BROWSER_APP_DRY_EXTERNAL=1`、`BROWSER_APP_EVAL` 啟動，由除錯掛鉤切畫面（ADR 0008）。`window-id` 找出最大的視窗並把 APP 叫到前景，再以 `screencapture -l` 拍下。
3. 四個場景：`main`（淺色）、`clock`（首頁指向沒人聽的 4598 埠，顯示離線時鐘，深色）、`settings`（`__baDebugCommand(1)`）、`pip`（`__baDebugCommand(7)`）。
4. 依 `captions.json` 的場景順序與 zh-Hant、en-US 兩語系，以 Chrome headless 套 `frame.html` 合成。尺寸不是 2880×1800 就停；有 alpha 通道就經 JPEG（品質 100）轉一次去掉。輸出 `dist/screenshots/<語系>/NN-<場景>.png`。
5. `asc-screenshots.sh` 對編輯中版本的每個語系目錄（略過 `raw`、略過版本沒有的語系）找或建 `APP_DESKTOP` 截圖組，刪掉原有截圖後依檔名順序上傳：預約、依 `uploadOperations` 分段 PUT、送 MD5 確認。最後輪詢處理狀態，有失敗或仍在處理就結束碼 1。

### 沙盒驗收（verify-sandbox.sh）

1. 同樣用 `.shots` bundle id 建置（entitlements 與正式版相同），以 `127.0.0.1:4599` 提供 `scripts/verify-sandbox/index.html`，設定首頁為 `http://localhost:4599/`。
2. 自動段：點往 `127.0.0.1` 的跨網站連結，靜態伺服器 15 秒內收到 `GET /ext-hit` 代表預設瀏覽器真的開了；點檔案欄位，APP 名下出現層級 8（modal panel）的視窗代表檔案選擇視窗有出現。`--auto-only` 到此結束。
3. 互動段：先 `tccutil reset` 這個 bundle id 的相機與麥克風授權，再提示人操作檔案上傳、相機與麥克風、通知。腳本等 APP 輸出的 `[verify]` 訊息判斷結果，每項最多等 10 分鐘。結束碼為失敗項數。

### 送審與撤回（asc-submit.sh）

1. `--withdraw`：找 `WAITING_FOR_REVIEW` 或 `IN_REVIEW` 的提交，確認後 PATCH `canceled`。每 15 秒查一次版本是否離開審查狀態，最多 10 分鐘。
2. 找可送審版本。`--build N` 每 30 秒查該建置一次，最多 60 分鐘，等它變成 `VALID` 再掛到版本上；`FAILED`、`INVALID` 直接結束。
3. 送審前檢查，缺一項就停：建置已掛上且 `VALID`；每個語系有描述、支援網址、Mac 截圖；年齡分級已填；審查資訊有聯絡電話。App Privacy 問卷 API 查不到，只印提醒。`--check` 到此結束。
4. 沒加 `--yes` 時詢問確認。沿用 `READY_FOR_REVIEW` 或 `UNRESOLVED_ISSUES`（被拒）的提交，沒有才新建；版本不在提交裡就加入。被拒的項目先標成 `resolved`，否則送出會回 409。最後 PATCH `submitted`。

### 出新版

改 `whats_new.txt` → `asc-metadata.sh --version <版本>` → 用相同 `VERSION`、更大 `BUILD_NUMBER` 跑 `package-mas.sh --upload` → `asc-submit.sh --build <建置號碼>`。要換掉審查中的版本時，先 `--withdraw`（審查排隊重來）。

## 業務規則

- 執行檔與 Developer ID 版相同，只換簽章。兩個額外 entitlement 不能放進 `packaging/entitlements.plist`：沒有對應描述檔的 APP 會被系統拒絕啟動。
- `BUILD_NUMBER` 每次上傳都要比上一次大；`VERSION` 要等於 App Store Connect 編輯中的版本。
- 新功能說明在 APP 從未上架過時不送（API 會拒絕）。
- 審查資訊第一次建立時電話必填；沒有 `ASC_REVIEW_PHONE` 就整段跳過，備註也寫不進去。
- 價格與上架地區只在尚未設定時建立（免費、全部地區且新地區自動上架），已設定不覆寫。
- 版權與審查聯絡人姓名、電話屬個人資料，只放 `.env`，不進 `packaging/appstore/`。

## 例外與平台差異

- 只支援 macOS；腳本要能在內建 bash 3.2 跑，`$(...)` 裡的函式失敗要自己 `exit`。
- `asc-api.sh` 的 `api` 遇到非 2xx 時印出 Apple 的錯誤與 `meta.associatedErrors`，回傳 1。
- `mas-signing.sh` 建憑證撞到數量上限，或已建立卻匯入鑰匙圈失敗時，要到 developer.apple.com 撤銷那張再重跑。
- 換一台 Mac 建置，要從「鑰匙圈存取」匯出兩張發行憑證（含私鑰）帶過去。
- `asc-screenshots.sh` 只接受 `WAITING_FOR_REVIEW` 以外的可編輯狀態，審查排隊中不能換截圖。
- `make-screenshots.sh` 需要終端機的「螢幕錄製」權限、Retina 主螢幕與 Google Chrome。

## 相關設定

| 設定欄位 | 作用 | 預設 |
|---|---|---|
| `ASC_API_KEY`、`ASC_API_ISSUER` | API 金鑰 ID 與 Issuer ID（環境變數優先，沒設才讀 `.env`） | 無，必填 |
| `ASC_USERNAME`、`ASC_KEYCHAIN_ITEM` | 不用 API 金鑰時的上傳帳號與鑰匙圈項目 | 無、`localcove-altool` |
| `ASC_COPYRIGHT` | 版本的版權欄位 | 無則略過 |
| `ASC_REVIEW_FIRST_NAME`、`ASC_REVIEW_LAST_NAME`、`ASC_REVIEW_PHONE` | 審查聯絡人 | 無 |
| `ENV_FILE` | 精靈寫入的檔案 | `.env` |
| `BUNDLE_ID`、`VERSION`、`BUILD_NUMBER` | 傳給 `build-mac.sh` | `cloud.jlab-app.localcove`、`0.1.0`、同 `VERSION` |
| `package-mas.sh --profile`／`--app-sign`／`--installer-sign`／`--skip-build`／`--upload` | 指定描述檔與憑證、沿用成品、上傳 | 自動尋找、不上傳 |
| `asc-submit.sh --build`／`--check`／`--yes`／`--withdraw` | 等建置並掛上、只檢查、免確認、撤回 | — |
| `packaging/appstore/settings.json` | `locales`、三個網址、`contentRightsDeclaration`、`reviewContactEmail`、`price`、`availability`、`ageRating` | zh-Hant、en-US；免費；全部地區 |
| `packaging/appstore/<語系>/*.txt` | `name`、`subtitle`（各 30 字）、`keywords`（100）、`promotional_text`（170）、`description`、`whats_new`（各 4000） | — |
| `packaging/appstore/review_notes.txt` | 給 App Review 的英文備註 | — |
| `packaging/appstore/screenshots/` | `demo/` 示範網頁、`frame.html` 合成版面、`captions.json` 場景與說明文字 | — |

## 相關程式

| 位置 | 角色 |
|---|---|
| `scripts/setup-mas.sh` | 一次性準備精靈 |
| `scripts/mas-signing.sh` 的 `ensure_cert`、`local_identity` | App ID、發行憑證、描述檔 |
| `scripts/package-mas.sh` 的 `is_mas_profile`、`find_identity` | MAS 簽章、打包、上傳 |
| `scripts/asc-metadata.sh` 的 `upsert_loc`、`check_len`、`has_price` | 上架資料寫入 |
| `scripts/make-screenshots.sh` 的 `scene`、`launch` | 拍攝與合成截圖 |
| `scripts/lib/window-id.swift` | 找 APP 視窗的 CGWindowID |
| `scripts/asc-screenshots.sh` 的 `upload_one` | 截圖上傳 |
| `scripts/verify-sandbox.sh` 的 `wait_log`、`scripts/verify-sandbox/index.html` | 沙盒驗收 |
| `scripts/asc-submit.sh` | 送審前檢查、送審、撤回 |
| `scripts/lib/asc-api.sh` 的 `jwt`、`api`、`env_value` | ES256 JWT（15 分鐘）與 API 呼叫、`.env` 補值 |
