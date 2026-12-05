//go:build windows

package main

import (
	_ "embed"
	"errors"
	"path/filepath"
	"sync"
	"unsafe"

	webview2 "github.com/jchv/go-webview2"
	"golang.org/x/sys/windows"
	"golang.org/x/sys/windows/registry"
)

//go:embed bridge.js
var bridgeJS string

const webView2DownloadURL = "https://developer.microsoft.com/microsoft-edge/webview2/"

type windowsView struct{ webview2.WebView }

func (v windowsView) Bind(name string, f any) error { return v.WebView.Bind(name, f) }

func newView(debug bool) (View, error) {
	// WebView2 預設把使用者資料夾放在 exe 旁邊，裝在 Program Files 時沒有寫入權限，要指到使用者設定目錄。
	dataPath := ""
	if dir, err := configDir(); err == nil {
		dataPath = filepath.Join(dir, "WebView2")
	}
	w := webview2.NewWithOptions(webview2.WebViewOptions{
		Debug:     debug,
		DataPath:  dataPath,
		AutoFocus: true,
		WindowOptions: webview2.WindowOptions{
			Title:  appName,
			Width:  1200,
			Height: 800,
			Center: true,
			// 圖示資源 ID 1，來自 rsrc_windows_<arch>.syso（scripts/make-icons.sh 產生）。
			IconId: 1,
		},
	})
	if w == nil {
		// 沒裝 WebView2 Runtime 時 NewWithOptions 回傳 nil。
		platformOpenExternal(webView2DownloadURL)
		return nil, errors.New("找不到 Microsoft Edge WebView2 Runtime，請安裝後再開啟。")
	}
	return windowsView{w}, nil
}

// Windows 沒有原生導覽政策可掛，換頁、開新視窗與快捷鍵都由注入的 bridge.js 回報。
func platformSetup(a *App) {
	a.view.Bind("__baDecide", func(target, current string, kind int) int {
		if a.HandleNavigation(target, current, NavKind(kind)) {
			return 1
		}
		return 0
	})
	a.view.Bind("__baCommand", func(cmd int, current string) {
		a.view.Dispatch(func() { a.Command(Command(cmd), current) })
	})
	a.view.Bind("__baCheck", func(current string) { a.CheckLoaded(current) })
	a.view.Init(bridgeJS)
}

func platformOpenExternal(target string) {
	windows.ShellExecute(0, windows.StringToUTF16Ptr("open"), windows.StringToUTF16Ptr(target), nil, nil, windows.SW_SHOWNORMAL)
}

func platformReload(a *App)  { a.view.Eval("location.reload()") }
func platformBack(a *App)    { a.view.Eval("history.back()") }
func platformForward(a *App) { a.view.Eval("history.forward()") }

var (
	user32                   = windows.NewLazySystemDLL("user32.dll")
	procSetWindowPos         = user32.NewProc("SetWindowPos")
	procGetWindowRect        = user32.NewProc("GetWindowRect")
	procSystemParametersInfo = user32.NewProc("SystemParametersInfoW")
	procGetDpiForWindow      = user32.NewProc("GetDpiForWindow")
	procMessageBox           = user32.NewProc("MessageBoxW")
	procShowWindow           = user32.NewProc("ShowWindow")
	procIsZoomed             = user32.NewProc("IsZoomed")
)

const (
	swpNoSize      = 0x0001
	swpNoMove      = 0x0002
	swpNoActivate  = 0x0010
	swpShowWindow  = 0x0040
	spiGetWorkArea = 0x0030
	swMaximize     = 3
	swRestore      = 9
)

var (
	hwndTopmost   = ^uintptr(0)     // HWND_TOPMOST = -1
	hwndNoTopmost = ^uintptr(0) - 1 // HWND_NOTOPMOST = -2
)

var (
	floatMu   sync.Mutex
	floating  bool
	savedRect windows.Rect
	// 從最大化的視窗進入子母畫面時，要先還原成一般視窗才能改大小，離開時再最大化回去。
	savedMaximized bool
	// onTop 是偏好設定的視窗置頂；子母畫面本來就置頂，離開時依這個值還原。
	onTop bool
)

func platformStartupWindow(a *App, maximized bool) {
	if !maximized {
		return
	}
	if hwnd := uintptr(a.view.(windowsView).Window()); hwnd != 0 {
		procShowWindow.Call(hwnd, swMaximize)
	}
}

func platformSetFloating(a *App, on bool, w, h int) bool {
	floatMu.Lock()
	defer floatMu.Unlock()
	if on == floating {
		return true
	}
	hwnd := uintptr(a.view.(windowsView).Window())
	if hwnd == 0 {
		return false
	}
	if on {
		zoomed, _, _ := procIsZoomed.Call(hwnd)
		savedMaximized = zoomed != 0
		if savedMaximized {
			procShowWindow.Call(hwnd, swRestore)
		}
		procGetWindowRect.Call(hwnd, uintptr(unsafe.Pointer(&savedRect)))
		var area windows.Rect
		procSystemParametersInfo.Call(spiGetWorkArea, 0, uintptr(unsafe.Pointer(&area)), 0)
		// 設定值是 96 DPI 下的點數，換成實際像素。
		scale := windowScale(hwnd)
		pw, ph := int(float64(w)*scale), int(float64(h)*scale)
		margin := int(16 * scale)
		x := int(area.Right) - pw - margin
		y := int(area.Bottom) - ph - margin
		procSetWindowPos.Call(hwnd, hwndTopmost, uintptr(x), uintptr(y), uintptr(pw), uintptr(ph), swpShowWindow)
	} else {
		r := savedRect
		after := hwndNoTopmost
		if onTop {
			after = hwndTopmost
		}
		procSetWindowPos.Call(hwnd, after, uintptr(r.Left), uintptr(r.Top), uintptr(r.Right-r.Left), uintptr(r.Bottom-r.Top), swpShowWindow|swpNoActivate)
		if savedMaximized {
			procShowWindow.Call(hwnd, swMaximize)
		}
	}
	floating = on
	return true
}

// Windows 的子母畫面大小沿用 platformSetFloating 的算法：整個視窗外框、以 96 DPI 的點為單位。
func platformFloatingGeometry(a *App) (w, h, maxW, maxH float64, ok bool) {
	floatMu.Lock()
	defer floatMu.Unlock()
	hwnd := uintptr(a.view.(windowsView).Window())
	if !floating || hwnd == 0 {
		return 0, 0, 0, 0, false
	}
	var r, area windows.Rect
	procGetWindowRect.Call(hwnd, uintptr(unsafe.Pointer(&r)))
	procSystemParametersInfo.Call(spiGetWorkArea, 0, uintptr(unsafe.Pointer(&area)), 0)
	scale := windowScale(hwnd)
	return float64(r.Right-r.Left) / scale, float64(r.Bottom-r.Top) / scale,
		float64(area.Right-area.Left)/scale - 32, float64(area.Bottom-area.Top)/scale - 32, true
}

// platformResizeFloating 調整子母畫面大小，右下角不動；超出工作區時往內推。
func platformResizeFloating(a *App, w, h float64) {
	floatMu.Lock()
	defer floatMu.Unlock()
	hwnd := uintptr(a.view.(windowsView).Window())
	if !floating || hwnd == 0 {
		return
	}
	var r, area windows.Rect
	procGetWindowRect.Call(hwnd, uintptr(unsafe.Pointer(&r)))
	procSystemParametersInfo.Call(spiGetWorkArea, 0, uintptr(unsafe.Pointer(&area)), 0)
	scale := windowScale(hwnd)
	pw, ph := int32(w*scale), int32(h*scale)
	x, y := max(r.Right-pw, area.Left), max(r.Bottom-ph, area.Top)
	procSetWindowPos.Call(hwnd, hwndTopmost, uintptr(x), uintptr(y), uintptr(pw), uintptr(ph), swpShowWindow)
}

// platformSetOnTop 切換視窗置頂；子母畫面中只記下來，離開時才生效。
func platformSetOnTop(a *App, on bool) {
	floatMu.Lock()
	defer floatMu.Unlock()
	onTop = on
	hwnd := uintptr(a.view.(windowsView).Window())
	if floating || hwnd == 0 {
		return
	}
	after := hwndNoTopmost
	if on {
		after = hwndTopmost
	}
	procSetWindowPos.Call(hwnd, after, 0, 0, 0, 0, swpNoMove|swpNoSize|swpNoActivate)
}

// Windows 的網頁通知交給 WebView2 自己處理，APP 不記權限，見 docs/adr/0014。
func platformSetNotifications(*App, map[string]string) {}

// go-webview2 沒有包 ClearBrowsingData；Windows 暫不發布，設定頁也不顯示這個按鈕。
func platformClearWebsiteData(_ *App, done func(error)) {
	done(errors.New("Windows 尚未支援清除網站資料"))
}

func windowScale(hwnd uintptr) float64 {
	if procGetDpiForWindow.Find() == nil {
		if dpi, _, _ := procGetDpiForWindow.Call(hwnd); dpi > 0 {
			return float64(dpi) / 96
		}
	}
	return 1
}

// Windows 沒有實作合成點擊，debug 驗收的 __baClick 在這裡不做事。
func platformDebugClick(x, y float64) {}

var procDwmSetWindowAttribute = windows.NewLazySystemDLL("dwmapi.dll").NewProc("DwmSetWindowAttribute")

const dwmwaUseImmersiveDarkMode = 20

// platformApplyTheme 只改標題列：go-webview2 沒有公開 WebView2 的 PreferredColorScheme，
// 外部網頁的 prefers-color-scheme 跟著 Windows 系統設定；內建頁面由 /theme.js 標 data-theme。
func platformApplyTheme(a *App, theme string) {
	hwnd := uintptr(a.view.(windowsView).Window())
	if hwnd == 0 || procDwmSetWindowAttribute.Find() != nil {
		return
	}
	dark := int32(0)
	if theme == ThemeDark || (theme != ThemeLight && systemPrefersDark()) {
		dark = 1
	}
	procDwmSetWindowAttribute.Call(hwnd, dwmwaUseImmersiveDarkMode, uintptr(unsafe.Pointer(&dark)), unsafe.Sizeof(dark))
}

func systemPrefersDark() bool {
	k, err := registry.OpenKey(registry.CURRENT_USER, `Software\Microsoft\Windows\CurrentVersion\Themes\Personalize`, registry.QUERY_VALUE)
	if err != nil {
		return false
	}
	defer k.Close()
	v, _, err := k.GetIntegerValue("AppsUseLightTheme")
	return err == nil && v == 0
}

func platformAlert(title, msg string) {
	procMessageBox.Call(0, uintptr(unsafe.Pointer(windows.StringToUTF16Ptr(msg))), uintptr(unsafe.Pointer(windows.StringToUTF16Ptr(title))), 0x10)
}
