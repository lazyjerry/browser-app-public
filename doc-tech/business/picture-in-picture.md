---
title: 子母畫面
updated: 2026-11-12
sources:
  - app.go
  - config.go
  - platform_darwin.go
  - platform_darwin.m
  - platform_windows.go
  - docpip.js
  - bridge.js
  - web/settings.html
adr:
  - docs/adr/0003-picture-in-picture.md
  - docs/adr/0013-always-on-top.md
---

# 子母畫面

子母畫面有兩條獨立的路：一是使用者用快捷鍵把整個 APP 視窗縮到螢幕右下角並置頂（APP 層級子母畫面，兩平台都有）；二是網頁自己呼叫 Document Picture-in-Picture API 開出可互動的置頂小視窗（macOS 由 `docpip.js` 補上，Windows 交給 WebView2）。網頁影片的系統子母畫面在 macOS 不支援，取捨見 [ADR 0003](../../docs/adr/0003-picture-in-picture.md)。

## 觸發情境

- 使用者按「子母畫面模式」（macOS ⇧⌘P、選單「顯示 › 子母畫面模式」；Windows Ctrl+Shift+P，由 `bridge.js` 攔鍵盤送 `__baCommand`）→ `App.Command` 的 `CmdTogglePip`。
- 使用者按放大／縮小（macOS ⌥⌘=／⌥⌘-；Windows Ctrl+Alt+=／Ctrl+Alt+-）→ `CmdPipLarger`／`CmdPipSmaller`。
- 使用者在子母畫面中直接結束 APP（macOS 的 `appWillTerminate`）。
- 網頁在使用者手勢內呼叫 `documentPictureInPicture.requestWindow()`（macOS）。

## 流程

**APP 層級子母畫面：進入與離開（`App.TogglePip`）**

1. 讀目前設定，依 `App.pip` 判斷這次是進入還是離開。
2. 離開時先呼叫 `rememberPipSize`，趁視窗還是小視窗時量下大小存回設定。
3. 呼叫 `platformSetFloating(entering, PipWidth, PipHeight)`；回傳 false 就整個中止，狀態不變。
4. 成功後更新 `App.pip`：進入時把當下網址記在 `pipReturnURL`，離開時清空。
5. 有設 `PipURL` 時才換頁：進入載入 `PipURL`，離開載入 `pipReturnURL`，兩者都走 `NavigateChecked`（外部網址經離線閘門與網址名單）。沒設 `PipURL` 就留在原頁。

**放大縮小（`App.ScalePip`）**

1. 不在子母畫面（`InPip` 為 false）時不做事。
2. `platformFloatingGeometry` 取得目前寬高與這個螢幕還放得下的上限，`scalePipSize` 算出新寬高，`platformResizeFloating` 套用，右下角不動。

**記住大小**

- `rememberPipSize` 把量到的寬高限制在 240×160 到 2000 之間，四捨五入存回 `PipWidth`／`PipHeight`，下次進入沿用。
- `WillTerminate`：macOS `appWillTerminate` 先呼叫 `goWillTerminate` → `App.WillTerminate`，在子母畫面中就存大小；之後原生層才把視窗還原成 `gSavedFrame`，一般視窗模式再 `saveFrameUsingName`，避免小視窗被存成下次開啟的大小（滿版模式不存）。

**Document PiP（macOS，`docpip.js` ＋ `platform_darwin.m`）**

1. `platformSetup` 把 `docpip.js` 註冊成每頁主框架的 user script；它只在頂層、非 `about:` 頁、且網頁沒有原生 `documentPictureInPicture` 時定義這個物件。
2. `requestWindow({width, height})` 先關掉舊的小視窗，同步呼叫 `window.open('about:blank#ba-docpip', '_blank', 'popup,…')`；拿不到視窗就回 `NotAllowedError`，拿到就觸發 `enter` 事件並回傳該視窗。
3. 原生層 `createWebViewWithConfiguration` 把網址解碼後比對 `kDocPipMarker`，命中就 `openDocPip`：用 WebKit 給的 configuration 建 WKWebView，放進右下角的 NSPanel 回傳。
4. 關閉一律走 `closeDocPip`：先在原頁執行 `__baDocPipClosed`（對小視窗送 `pagehide` 再 `close()`），完成後 `finishDocPip` 才真的關。

## 業務規則

- 縮放比例固定 1.25 倍（`pipScaleStep`），縮小是 1/1.25。
- `scalePipSize`：倍率先受「可用範圍 ÷ 目前大小」與 2000 點上限壓低，再受 240×160 下限墊高；兩者衝突時以下限為準。寬高等比例變動，寬或高小於等於 0 時原樣回傳。
- 設定頁欄位與 `normalizeConfig` 接受寬 240～2000、高 160～2000（下限與視窗 `minSize` 一致），表單擋下超出範圍的值；手改設定檔超出範圍時重設為 480×320。
- `PipURL` 選填；有填時經 `normalizeWebURL` 正規化，被黑名單擋下或不在白名單內就不給存。
- 子母畫面中離開時回到的是進入當下的網址；當下網址是空字串時 `NavigateChecked` 會改回首頁。
- 子母畫面本來就置頂；子母畫面中切換「視窗置頂」只記下來，離開時才依設定還原層級（見 [視窗與外觀](window-appearance.md)）。
- Document PiP 一次只開一個，再開會先關舊的；預設 480×320，限制在 160×90 到螢幕可用範圍（扣 16 點邊距）之間；不受「視窗置頂」開關影響，一律浮動層級。
- Document PiP 小視窗內自己的換頁（`NavOther`）比照 iframe 只套網址名單，被擋下時直接取消，不把主視窗換成封鎖頁；點連結照一般換頁規則。
- 原頁換頁或重新整理時（`pagehide`）小視窗一起關；小視窗的 WebContent 程序結束時直接關，不重新載入。
- `requestWindow` 不能在 `await` 之後呼叫：`javaScriptCanOpenWindowsAutomatically` 關閉，離開使用者手勢的 `window.open` 會回 null。

## 例外與平台差異

- macOS 視窗在原生全螢幕時，`ba_set_floating` 嗶一聲並回傳失敗，不切換子母畫面。
- macOS 進入時：保存視窗 frame、層級與 collection behavior，層級改 `NSFloatingWindowLevel`，拿掉 `FullScreenPrimary`、加上 `CanJoinAllSpaces` 與 `FullScreenAuxiliary`（跟著切換桌面空間），以動畫移到可用範圍右下角、邊距 16 點；選單項目打勾。寬高指的是內容區大小。
- Windows 進入時：視窗若是最大化先 `SW_RESTORE`，記下外框位置，換算 DPI 後以 `HWND_TOPMOST` 移到工作區右下角、邊距 16 點；離開時還原外框位置，依「視窗置頂」設定決定是否仍 topmost，原本最大化就再最大化。寬高指的是整個視窗外框，以 96 DPI 的點為單位。
- Windows 沒有呼叫 `WillTerminate`，在子母畫面中直接結束 APP 不會記住大小。
- Windows 不注入 `docpip.js`；網頁的 Document PiP 是否可用取決於 WebView2 本身。
- 小視窗關閉鈕的路徑（`windowShouldClose` → `closeDocPip`）沒有自動驗證。

## 相關設定

| 設定欄位 | 作用 | 預設 |
|---|---|---|
| `pipURL` | 進入子母畫面時改載入的網址，空字串代表沿用目前頁面 | 空字串 |
| `pipWidth` | 子母畫面寬（點），離開或結束時更新 | 480 |
| `pipHeight` | 子母畫面高（點），離開或結束時更新 | 320 |
| `alwaysOnTop` | 離開子母畫面時要還原成置頂或一般層級 | false |

## 相關程式

| 位置 | 角色 |
|---|---|
| `app.go` `TogglePip`、`ScalePip`、`scalePipSize`、`rememberPipSize`、`WillTerminate`、`InPip` | 平台無關的狀態與尺寸計算 |
| `platform_darwin.go` `platformSetFloating`、`platformFloatingGeometry`、`platformResizeFloating`、`goWillTerminate` | 轉呼叫 macOS 原生層 |
| `platform_darwin.m` `ba_set_floating`、`ba_floating_geometry`、`ba_resize_floating`、`appWillTerminate` | macOS 視窗縮放、層級與結束前還原 |
| `platform_darwin.m` `openDocPip`、`closeDocPip`、`finishDocPip`、`createWebViewWithConfiguration` | macOS Document PiP 小視窗 |
| `docpip.js` | 網頁端 `documentPictureInPicture` 補丁 |
| `platform_windows.go` `platformSetFloating`、`platformFloatingGeometry`、`platformResizeFloating` | Windows 視窗位置、topmost 與 DPI 換算 |
| `bridge.js` | Windows 子母畫面快捷鍵 |
| `web/settings.html` | 子母畫面網址與寬高欄位 |
