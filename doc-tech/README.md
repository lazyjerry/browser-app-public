---
title: 技術文件索引
updated: 2026-11-11
sources: []
adr: []
---

# 技術文件索引

`doc-tech/` 描述 Localcove **現在**怎麼運作：產品與技術棧、功能、程式碼結構、各 use case 的業務邏輯。決策的背景與取捨寫在 [docs/adr/](../docs/adr/README.md)，這裡只連結不重抄。

## 文件

| 文件 | 內容 |
|---|---|
| [01-overview.md](01-overview.md) | 產品簡介、技術棧、架構要點 |
| [02-features.md](02-features.md) | 功能清單，依 use case 分類，附平台支援與對應的業務邏輯文件 |
| [03-code-structure.md](03-code-structure.md) | 目錄、檔案職責、平台層函式、跨檔一致性、測試 |
| [business/](business/README.md) | 業務邏輯，一個 use case 一份，另有索引 |

## Meta 格式

每份文件開頭是 YAML front matter：

```yaml
---
title: 文件標題
updated: 2026-11-11      # 最後修改日期（YYYY-MM-DD），作為版本依據
sources:                 # 這份描述到的程式檔，相對專案根；目錄以 / 結尾代表整個目錄
  - app.go
adr:                     # 相關 ADR，相對專案根；沒有就 []
  - docs/adr/0004-offline-gate-three-clock.md
---
```

- `updated` 只在內容實際變動時改成當天日期。
- `sources` 是同步判斷的依據：改到其中任一檔，就要檢查這份文件是否還正確。
- 業務邏輯文件依樣板 [docs/templates/doc-tech-business.md](../docs/templates/doc-tech-business.md) 產出。

## 同步更新

改程式時要同步更新文件，規則寫在專案根的 [AGENTS.md](../AGENTS.md)〈技術文件同步更新〉。
