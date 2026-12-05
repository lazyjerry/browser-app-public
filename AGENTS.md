# 專案共用規範

給所有協作者與 AI 工具（Claude Code 經 `CLAUDE.md` 匯入本檔）。

## 技術文件同步更新

`doc-tech/` 描述程式現況（簡介、功能清單、程式碼結構、業務邏輯），改程式時要在**同一個變更**裡同步更新，文件與程式不可脫節。

### 判斷要更新哪幾份

每份文件的 front matter `sources` 列出它描述的檔案。改到的檔案出現在某份的 `sources`（`web/` 這種以 `/` 結尾的寫法代表整個目錄）→ 檢查該份並更新。查法：

```bash
grep -rlF -- "- app.go" doc-tech
```

另依變更性質對照：

| 變更 | 要更新 |
|---|---|
| 流程、判斷條件、預設值、錯誤處理改變 | 對應的 `doc-tech/business/*.md` |
| 新增或移除功能、平台支援度改變 | `doc-tech/02-features.md` 與對應的業務邏輯文件 |
| 新增、刪除、改名頂層檔案或目錄；新增平台層函式或 `App` 方法 | `doc-tech/03-code-structure.md` |
| 依賴、Go 版本、最低系統版本、WebView 技術改變 | `doc-tech/01-overview.md` |
| 新的 use case | 依 `docs/templates/doc-tech-business.md` 新建 `doc-tech/business/<名稱>.md`，並加進 `doc-tech/business/README.md` 與 `02-features.md` |
| 檔案新增、刪除、改名 | 修正所有引用它的 `sources` |

### 更新時

- 內容有改的文件，`updated` 改成當天日期（`YYYY-MM-DD`）；沒改內容就不動日期。
- 只改行為描述需要改的段落，不整份重寫。
- 純重構（行為不變）：只修正 `sources` 與文件中的檔名、函式名稱。
- 文件寫現況，ADR 寫決策理由。改動推翻了某份 ADR 的決策時，另外更新或新增 ADR，文件只連結。
- 不寫入裝置絕對路徑、個人帳號、金鑰或 token 值（只寫變數名稱）。

### 交付前

列出這次改到的檔案，逐一確認上面查到的文件都已更新；沒有需要更新的，在 commit 或 PR 說明裡寫一句「doc-tech 不受影響」。
