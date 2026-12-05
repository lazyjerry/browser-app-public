# App Store 截圖素材

`scripts/make-screenshots.sh` 用這裡的素材產生截圖到 `dist/screenshots/<語系>/`，`scripts/asc-screenshots.sh` 上傳。

- `demo/`：截圖用的示範網頁工具（虛構的本機 AI 工具），由腳本在 localhost 起一個靜態伺服器提供；`?pip=1` 是子母畫面用的精簡版
- `frame.html`：合成用的版面（1440×900，以 2 倍輸出成 2880×1800），網址參數帶入說明文字與視窗截圖
- `captions.json`：各場景、各語系的說明文字
