# 0011 Cookie 與網站資料的保存

- 狀態：已採用
- 日期：2026-11-03

## 背景

確認 APP 重開後會不會記住 cookie（網站登入狀態），以及資料存在哪裡。

## 決策

維持現狀：使用 WebView 預設的持久資料儲存，不另開「無痕」或自訂資料夾。

- macOS：webview_go 用預設的 `WKWebViewConfiguration`，資料存在系統依 bundle id 分配的位置：
  - Cookie：`~/Library/HTTPStorages/<bundle id>.binarycookies`
  - localStorage、IndexedDB、快取：`~/Library/WebKit/<bundle id>/`
- Windows：WebView2 的資料夾固定在 `%AppData%\Localcove\WebView2`，同樣是持久的。

## 後果

macOS 實測（本機測試站送出兩種 cookie 並寫 localStorage，結束 APP 後重開）：

| 資料 | 重開後 |
|------|--------|
| 有 `Max-Age`／`Expires` 的 cookie | 保留 |
| 沒有期限的 session cookie | 清除（與一般瀏覽器相同） |
| localStorage | 保留 |

網站的「記住我」登入可以跨次開啟沿用；只靠 session cookie 的登入，每次開 APP 都要重登。

## 注意事項

- **改 `BUNDLE_ID` 等於換一個資料夾**：cookie 與 localStorage 都跟著 bundle id 走，改了之後所有網站都會變成未登入。沒有包成 .app、直接執行 `go run` 或裸執行檔時，bundle id 是執行檔名稱（`browserapp`），也是另一份資料。
- **cookie 不分埠號**：`localhost:4546` 與 `localhost:4600` 共用 `localhost` 的 cookie，本機同時測多個站時會互相看到。
- **上架 Mac App Store 開沙盒後**，資料會搬進 `~/Library/Containers/<bundle id>/`，從 Developer ID 版改裝 MAS 版時舊的登入狀態不會帶過去。
- macOS 偏好設定有「清除網站資料」按鈕：用公開 API `WKWebsiteDataStore removeDataOfTypes:` 清除所有類型（含記憶體中的 session cookie），立即生效、不用重開；偏好設定與網站通知權限不受影響。Windows 暫不提供（go-webview2 沒有包 ClearBrowsingData），需要時結束 APP 後手動刪除資料夾。
- Windows 尚未實機驗證。
