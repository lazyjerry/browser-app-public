# 0015 macOS 自建 WKWebView 層，取代 webview_go

- 狀態：已採用
- 日期：2026-11-03

## 背景

上架 Mac App Store 必須拿掉私有 API。本專案自己的 `allowsPictureInPictureMediaPlayback` 已移除（[0003](0003-picture-in-picture.md)），剩下的都在 webview_go：它建立 WKWebView 時，用 KVC 設定 WKPreferences 的 `fullScreenEnabled`、`javaScriptCanAccessClipboard`、`DOMPasteAllowed`，debug 時另設 `developerExtrasEnabled`。這些字串都留在執行檔裡。

決定不分 Developer ID 版與 MAS 版，用同一個建置；最低 macOS 版本可以提高。

## 決策

- **移除 webview_go**：`platform_darwin.m` 的 `ba_create` 自己建 NSWindow 與 WKWebView，其餘由 `ba_run`、`ba_dispatch`、`ba_navigate`、`ba_add_user_script`、`ba_eval`、`ba_bind_enable` 提供；Go 端的 `darwinView` 照 `app.go` 的 `View` 介面實作。Windows 仍用 go-webview2，不受影響。
- **只用公開 API**：
  - 網頁元素全螢幕：改用 `WKPreferences.elementFullscreenEnabled`。
  - debug 的網頁檢查器：改用 `WKWebView.inspectable`（macOS 13.3 起才有，以 `@available` 判斷）。
  - 剪貼簿兩項不找替代：拿掉後的行為跟 Safari 相同。
- **Developer ID 與 Mac App Store 用同一個建置**，不另開 MAS 版。
- **最低 macOS 13.0**：這是 Go 1.27 的下限，也涵蓋 `elementFullscreenEnabled`（12.3）。`scripts/build-mac.sh` 的 `MIN_MACOS` 同時決定執行檔的 minos 與 Info.plist 的 `LSMinimumSystemVersion`。

## 後果

- 執行檔掃不到上述私有設定的字串，也掃不到 `setValue:forKey:`，不再連結 libc++，編譯沒有任何警告。
- 網頁不再被注入 webview_go 的 `window.external`。
- 剪貼簿行為跟 Safari 一樣：
  - 網頁沒有使用者點擊時寫不進剪貼簿；點擊內的 `execCommand('copy')` 照常可用。
  - 網頁要讀「從別的 APP 複製來的內容」時，WebKit 會跳出「貼上」確認選單；同一網站自己複製的內容，以及使用者按 ⌘V，都不受影響。
- `Bind` 只做 debug 驗收掛鉤需要的部分：參數用 JSON 傳遞，沒有回傳值。
- 關閉主視窗改走 `NSApp terminate`。webview_go 原本只停止事件迴圈，不會觸發 `NSApplicationWillTerminateNotification`；現在按紅色關閉鈕結束時，也會記住子母畫面的大小與視窗位置。
- 已用 [0008](0008-headless-verification.md) 的方式回歸驗收：
  - 閘門頁轉址。
  - 換頁分流：跨站連結、`target=_blank`、手勢內 `window.open` 交出去；非手勢 `window.open` 擋下；同站連結留在 APP。
  - Document PiP、APP 層級子母畫面與結束時記住大小。
  - 清除網站資料。
  - 通知橋接存在、`document.fullscreenEnabled` 為 true。
- **沙盒也在同一個建置**：`packaging/entitlements.plist` 同時用於 Developer ID、MAS 與本機 ad-hoc 建置。已在本機沙盒下回歸驗收（同上幾項），設定檔與網站資料改存在 `~/Library/Containers/<bundle id>/`。
- **MAS 版是同一份執行檔換簽章**：`scripts/package-mas.sh` 嵌入 Mac App Store 描述檔，entitlements 以 `packaging/entitlements.plist` 為底，加上 `com.apple.application-identifier` 與 `com.apple.developer.team-identifier`（TestFlight 與送審要求）。這兩個鍵不能放進共用的 entitlements：沒有對應描述檔的 Developer ID 版與 ad-hoc 版會被系統拒絕啟動。
- **從沒有沙盒的版本升級，設定與登入狀態不會帶過去**：舊資料留在 `~/Library/Application Support/Localcove/` 與 `~/Library/WebKit/<bundle id>/`，沙盒版讀不到。目前只有 2026-11-03 公證的 0.1.0 是沒有沙盒的版本，所以沒有做搬移。

## 注意事項

- **最低版本要用 `CGO_CFLAGS`／`CGO_LDFLAGS` 指定**：`-mmacosx-version-min` 要放在這兩個變數裡。只設 `MACOSX_DEPLOYMENT_TARGET` 不夠，它不在 Go 建置快取的鍵裡，會沿用先前以建置機系統版本編出來的 cgo 物件，連結器警告「built for newer macOS version」。什麼都不設的話，minos 就是建置機的系統版本：2026-11-03 公證的 0.1.0 是 minos 26.0，舊版 macOS 打不開。
- **`DOMPasteAllowed` 不能用 `valueForKey:` 讀取**：會丟 NSUnknownKeyException。寫入可以，因為 WebKit 有 `_setDOMPasteAllowed:`。
- **`platform_darwin.m` 是 MRC**：`gWindow`、`gWebView`、`gBindHandler` 在建立時就持有，生命週期等同 APP；`NSWindow` 要設 `releasedWhenClosed = NO`。
- **自動驗收的第一次點擊不一定有效**：剛啟動時 `__baClick` 的第一次點擊可能被拿去啟用視窗，等 2 秒以上再點。
- **沙盒容器第一次建立時啟動較慢**：系統會初始化鍵盤配置等資料，期間自動驗收的點擊可能被吃掉；同一個容器第二次啟動就正常。
- **按紅色關閉鈕結束的路徑沒有自動驗證**：合成事件點不到標題列，只驗證了 `NSRunningApplication terminate` 送出的結束事件。
- **`navigator.clipboard` 與 `requestFullscreen` 的真實點擊行為要人工確認**：合成點擊拿不到這兩個 API 要求的 transient activation，現狀與拿掉私有設定後都一樣，所以自動測試只能確認 API 存在。
