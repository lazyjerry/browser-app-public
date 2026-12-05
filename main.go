package main

import (
	"log"
	"os"
	"runtime"
)

func init() {
	// webview 的 UI 呼叫必須在主執行緒，main goroutine 要釘在主執行緒上。
	runtime.LockOSThread()
}

func main() {
	store, err := loadConfigStore()
	if err != nil {
		fatal("讀取偏好設定失敗：" + err.Error())
	}
	srv, err := startLocalServer(store)
	if err != nil {
		fatal("啟動內建頁面伺服器失敗：" + err.Error())
	}

	debug := os.Getenv("BROWSER_APP_DEBUG") == "1"
	view, err := newView(debug)
	if err != nil {
		fatal(err.Error())
	}
	defer view.Destroy()

	theApp = &App{store: store, srv: srv, view: view}
	platformSetup(theApp)
	platformStartupWindow(theApp, store.Get().StartupWindow == WindowMaximized)
	platformApplyTheme(theApp, store.Get().Theme)
	platformSetOnTop(theApp, store.Get().AlwaysOnTop)
	platformSetNotifications(theApp, theApp.NotificationPermissions(store.Get().Notifications))
	// 偏好設定存檔後立即套用外觀、置頂與通知權限；Save 在 HTTP goroutine 上呼叫，UI 操作丟回主執行緒。
	store.OnSave(func(c Config) {
		view.Dispatch(func() {
			platformApplyTheme(theApp, c.Theme)
			platformSetOnTop(theApp, c.AlwaysOnTop)
			platformSetNotifications(theApp, theApp.NotificationPermissions(c.Notifications))
		})
	})
	srv.OnClearData(theApp.ClearWebsiteData)
	if debug {
		setupDebug(theApp)
	}

	// 開發用：BROWSER_APP_URL 暫時覆寫首頁，不寫回偏好設定。
	if u := os.Getenv("BROWSER_APP_URL"); u != "" {
		theApp.NavigateChecked(u)
	} else {
		theApp.GoHome()
	}
	view.Run()
}

func fatal(msg string) {
	log.Println(msg)
	platformAlert(appName, msg)
	os.Exit(1)
}
