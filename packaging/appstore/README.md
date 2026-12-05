# App Store 上架資料

`scripts/asc-metadata.sh` 把這個目錄的內容寫到 App Store Connect；改完文字直接重跑即可，內容相同等於沒變。

- `settings.json`：不分語系的設定：網址、第三方內容聲明、年齡分級問卷、價格與地區、審查聯絡 email
- `<語系>/`：每個語系一份
  - `name.txt`（30 字內）、`subtitle.txt`（30 字內）
  - `promotional_text.txt`（170 字內）、`description.txt`（4000 字內）
  - `keywords.txt`（逗號分隔，100 字內；不必重複名稱裡的字）
  - `whats_new.txt`（新功能，4000 字內）：只有更新版能填，第一個版本 API 會拒絕；每次出新版都要改寫
- `review_notes.txt`：給 App Review 的備註（英文）

版權與審查聯絡人姓名、電話屬於個人資料，不放這裡，寫在 `.env`：`ASC_COPYRIGHT`、`ASC_REVIEW_FIRST_NAME`、`ASC_REVIEW_LAST_NAME`、`ASC_REVIEW_PHONE`。

API 不支援的，要在網頁做：App Privacy 問卷（Data Not Collected）、截圖。
