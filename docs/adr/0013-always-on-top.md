# 0013 視窗置頂

- 狀態：已採用
- 日期：2026-11-03

## 背景

需要一個開關，讓 APP 視窗一直浮在其他 APP 的視窗上，不被蓋住。跟子母畫面不同：視窗大小與位置不變，只改層級。

## 決策

- 偏好設定新增「視窗置頂」（`alwaysOnTop`，預設關閉）。啟動時套用；存檔後由 `ConfigStore.OnSave` 丟回主執行緒呼叫 `platformSetOnTop`，跟深色模式一樣不用重開。
- macOS：「視窗」選單加「視窗置頂」（打勾表示開啟，沒有快捷鍵），按下去由 `App.ToggleOnTop` 改設定並存檔，走同一條套用路徑。設定頁也有勾選框。
  - 開啟時視窗層級設為 `NSFloatingWindowLevel`，關閉時回 `NSNormalWindowLevel`。
- Windows：`SetWindowPos` 設 `HWND_TOPMOST`／`HWND_NOTOPMOST`，帶 `SWP_NOMOVE|SWP_NOSIZE|SWP_NOACTIVATE`，不搶焦點、不動位置。Windows 沒有原生選單，只能從設定頁切換。
- 跟 APP 層級子母畫面的關係：子母畫面本來就置頂。
  - 子母畫面中切換置頂只記下來（macOS 改 `gSavedLevel`，Windows 改 `onTop`），不改當下層級。
  - 離開子母畫面時依當下的設定還原。

## 後果

- macOS 已驗證（用 CGWindowList 讀視窗層級）：
  - 啟動時設定為開 → layer 3；
  - 選單切換 → 0、3；
  - 設定頁勾選並儲存 → 0 變 3，設定檔同步寫入；
  - 子母畫面中關掉置頂仍是 3，離開後變 0。
- Windows 只確認交叉編譯。

## 注意事項

- **浮動層級蓋不過其他 APP 的全螢幕**：macOS 的全螢幕 APP 在自己的桌面空間，置頂視窗不會跟過去；要跟著所有空間跑的是子母畫面（`CanJoinAllSpaces`），一般置頂沒有加，避免整個視窗跟著切換桌面。
- **系統對話框與 APP 自己的 JS 對話框仍在置頂視窗之上**：它們是 modal panel，層級比浮動視窗高，屬正常行為。
- **Document PiP 小視窗不受這個開關影響**，一律浮動（[0003](0003-picture-in-picture.md)）。
- Windows 的置頂與子母畫面切換尚未在實機驗證。
