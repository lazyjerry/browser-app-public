package main

import (
	"log"
	"os"
	"strconv"
)

// setupDebug 只在 BROWSER_APP_DEBUG=1 時啟用：每頁載入後把頁面狀態印到 stdout，
// BROWSER_APP_EVAL 可再附一段 JS（用 __baLog(...) 回報、__baClick(x, y) 合成原生點擊、__baDebugCommand(n, location.href) 送選單指令），供沒有螢幕權限的環境做自動驗收。
func setupDebug(a *App) {
	dryExternal = os.Getenv("BROWSER_APP_DRY_EXTERNAL") == "1"
	a.view.Bind("__baLog", func(msg string) { log.Println("[page]", msg) })
	a.view.Bind("__baClick", func(x, y float64) { a.view.Dispatch(func() { platformDebugClick(x, y) }) })
	a.view.Bind("__baDebugCommand", func(cmd int, current string) { a.view.Dispatch(func() { a.Command(Command(cmd), current) }) })
	extra := os.Getenv("BROWSER_APP_EVAL")
	a.view.Init(`window.addEventListener('load', () => {
  if (window.top !== window) return;
  const info = {
    url: location.href,
    title: document.title,
    pictureInPictureEnabled: !!document.pictureInPictureEnabled,
    documentPictureInPicture: typeof window.documentPictureInPicture?.requestWindow === 'function',
    canvasCaptureStream: typeof HTMLCanvasElement.prototype.captureStream === 'function',
    notification: typeof window.Notification,
    serviceWorker: 'serviceWorker' in navigator,
  };
  window.__baLog(JSON.stringify(info));
  try { ` + extra + ` } catch (e) { window.__baLog('eval error: ' + e); }
});`)
	log.Println("[debug] local origin", a.srv.origin, "pid", strconv.Itoa(os.Getpid()))
}
