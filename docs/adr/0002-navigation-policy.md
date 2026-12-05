# 0002 換頁與多頁面交給預設瀏覽器的導覽政策

- 狀態：已採用
- 日期：2026-11-03

## 背景

APP 是「單頁」瀏覽器：只顯示一個設定好的網站。使用者點連結換頁或開新分頁時，要改用系統預設瀏覽器開啟。但不能什麼都往外丟：登入流程的重新導向、表單送出、SPA 的站內路由都要留在 APP 裡，不然網站根本不能用。

## 決策

判斷集中在 `navigation.go` 的 `decideNavigation`，兩個平台共用：

| 情況 | 結果 |
|------|------|
| 開新視窗（`target=_blank`、`window.open`、⌘點擊） | 一律交給預設瀏覽器 |
| 使用者點連結換到另一份文件 | 政策 `cross-origin`（預設）：跨網站才交出去；政策 `all`：任何換頁都交出去 |
| 只改 `#錨點` | 留在 APP |
| 表單送出、伺服器重新導向、JS 改 `location` | 留在 APP（SSO 登入要靠這個） |
| `mailto:`、`vscode:` 等自訂 scheme | 交給系統；自訂 scheme 只在使用者手勢內放行 |
| APP 自己的本機頁（設定、離線頁） | 放行 |

交給系統前再過 `externalAllowed`：`file:`、`javascript:`、`data:`、`blob:`、`about:` 一律不開。

平台接法：

- macOS：WKNavigationDelegate 的 `decidePolicyForNavigationAction`（`navigationType == LinkActivated` 才算使用者點連結）＋ WKUIDelegate 的 `createWebViewWithConfiguration`（新視窗，回傳 nil 不建 WebView）。
- Windows：go-webview2 沒有對應事件，改由注入的 `bridge.js` 攔點擊與 `window.open`，非同步問 Go 的 `__baDecide`，見 [0007](0007-windows-webview2.md)。

## 後果

- 一般網站（含 SPA、SSO）可以正常使用，只有「離開這個網站」的動作會跳到預設瀏覽器。
- 偏好設定可切換 `cross-origin`／`all` 兩種政策。

## 注意事項

- **沒有使用者手勢的 `window.open` 必須擋**：macOS 的 WKWebView 實測預設允許網頁自動開新視窗，網頁可以用計時器一直叫出預設瀏覽器的分頁。`ba_setup` 設 `javaScriptCanOpenWindowsAutomatically = NO`（公開 API）後，非手勢的 `window.open` 不會再走到 `createWebViewWithConfiguration`，已實測。
- **iframe 的導覽不能套政策**：`targetFrame` 不是主框架時直接放行，否則嵌入的影片、地圖、登入元件都會被丟到外部。
- **`targetFrame == nil` 代表新視窗**：用這個判斷，不要只看 `navigationType`。
- **取消導覽會觸發 WebKitErrorDomain 102**：policy 取消後 `didFailProvisionalNavigation` 會收到錯誤 102（Frame load interrupted），被打斷的載入則是 `NSURLErrorCancelled`（-999）。兩者都不能當成「網站掛了」去顯示離線頁，`platform_darwin.m` 已排除。
- **無法顯示的回應（下載）交給預設瀏覽器**：`decidePolicyForNavigationResponse` 在 `canShowMIMEType == NO` 時把網址交出去並取消，APP 本身不處理下載。
