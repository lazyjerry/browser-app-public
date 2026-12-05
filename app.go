package main

import (
	"errors"
	"log"
	"maps"
	"math"
	"sync"
	"time"
)

// View 是兩個平台 webview 函式庫共同的最小介面（macOS：webview_go；Windows：go-webview2）。
type View interface {
	Run()
	Destroy()
	Terminate()
	Dispatch(func())
	Navigate(url string)
	Init(js string)
	Eval(js string)
	Bind(name string, f any) error
}

// 選單與快捷鍵送進來的指令。數值要跟 platform_darwin.m 的選單 tag 一致。
type Command int

const (
	CmdPreferences Command = iota + 1
	CmdHome
	CmdReload
	CmdBack
	CmdForward
	CmdOpenInBrowser
	CmdTogglePip
	CmdPipLarger
	CmdPipSmaller
	CmdToggleOnTop
)

type App struct {
	store *ConfigStore
	srv   *LocalServer
	view  View

	mu           sync.Mutex
	pip          bool
	pipReturnURL string
	// localNotify 是內建頁面（功能測試）的通知權限，只在這次執行期間有效，見 NotificationPermissions。
	localNotify map[string]string
}

// theApp 給 cgo 回呼找回 App；cgo 不能把 Go 指標交給 C 保存。
var theApp *App

// GoHome 一律先進 APP 內建的離線頁：它探測首頁，能連就 location.replace 過去，連不上就留下來顯示時鐘並定時重試。
func (a *App) GoHome() {
	home := a.store.Get().HomeURL
	if home == "" {
		// 正常不會發生（存檔時擋掉空首頁）；留著避免跟 NavigateChecked 互相呼叫。離線頁會提示去填首頁。
		a.view.Navigate(a.srv.OfflineURL(""))
		return
	}
	a.NavigateChecked(home)
}

// NavigateChecked 載入外部網址前同樣經過離線頁探測；APP 內建頁面直接載入，被名單擋下的直接顯示封鎖頁。
func (a *App) NavigateChecked(target string) {
	if target == "" {
		a.GoHome()
		return
	}
	if a.srv.IsLocal(target) {
		a.view.Navigate(target)
		return
	}
	if reason, rule := listBlockReason(target, a.store.Get()); reason != "" {
		a.view.Navigate(a.srv.BlockedURL(target, reason, rule))
		return
	}
	a.view.Navigate(a.srv.OfflineURL(target))
}

// showBlocked 改顯示封鎖頁。導覽政策的回呼裡不能直接換頁，丟回主執行緒等這次導覽取消後再載入。
func (a *App) showBlocked(target, reason, rule string) {
	page := a.srv.BlockedURL(target, reason, rule)
	a.view.Dispatch(func() { a.view.Navigate(page) })
}

// CheckLoaded 給攔不到導覽的平台（Windows）在頁面載入後補查名單，被擋下就換成封鎖頁。
func (a *App) CheckLoaded(target string) {
	if a.srv.IsLocal(target) {
		return
	}
	if reason, rule := listBlockReason(target, a.store.Get()); reason != "" {
		a.showBlocked(target, reason, rule)
	}
}

// HandleNavigation 回傳 true 代表取消這次 webview 內的導覽（已交給系統、改顯示封鎖頁或直接擋掉）。
func (a *App) HandleNavigation(target, current string, kind NavKind) bool {
	cfg := a.store.Get()
	if !a.srv.IsLocal(target) {
		if reason, rule := listBlockReason(target, cfg); reason != "" {
			switch {
			case reason == reasonAllowlistExternal && (kind == NavLink || kind == NavNewWindow):
				// 使用者點的才交出去；重新導向、JS 換頁沒有手勢，交出去會讓網頁能一直叫出外部分頁。
				openExternal(target)
			case reason == reasonAllowlistExternal && kind == NavFrame:
				return false
			case kind != NavFrame:
				a.showBlocked(target, reason, rule)
			}
			return true
		}
	}
	if kind == NavFrame {
		return false
	}
	d := decideNavigation(target, current, kind, cfg.NavPolicy, a.srv.origin)
	if d == NavAllow {
		return false
	}
	if externalAllowed(target, kind != NavOther) {
		openExternal(target)
	}
	return true
}

// HandleLoadFailed 在主框架載入失敗（伺服器關了、斷網）時切到離線頁，離線頁會持續重試原網址。
func (a *App) HandleLoadFailed(failedURL string) {
	if failedURL == "" || a.srv.IsLocal(failedURL) {
		return
	}
	if _, err := normalizeWebURL(failedURL, true); err != nil {
		return
	}
	a.view.Navigate(a.srv.OfflineURL(failedURL))
}

// Command 在 UI 執行緒上執行；current 是目前頁面網址。
func (a *App) Command(cmd Command, current string) {
	switch cmd {
	case CmdPreferences:
		if a.srv.IsLocal(current) {
			current = a.store.Get().HomeURL
		}
		a.view.Navigate(a.srv.SettingsURL(current))
	case CmdHome:
		a.GoHome()
	case CmdReload:
		// 停在離線頁或設定頁時，重新載入的意思是「再試一次首頁」。
		if a.srv.IsLocal(current) {
			a.GoHome()
			return
		}
		platformReload(a)
	case CmdBack:
		platformBack(a)
	case CmdForward:
		platformForward(a)
	case CmdOpenInBrowser:
		if current != "" && !a.srv.IsLocal(current) && externalAllowed(current, true) {
			openExternal(current)
		}
	case CmdTogglePip:
		a.TogglePip(current)
	case CmdPipLarger:
		a.ScalePip(pipScaleStep)
	case CmdPipSmaller:
		a.ScalePip(1 / pipScaleStep)
	case CmdToggleOnTop:
		a.ToggleOnTop()
	}
}

// ToggleOnTop 切換視窗置頂並存回偏好設定；實際套用到視窗由存檔後的 OnSave 處理。
func (a *App) ToggleOnTop() {
	if _, err := a.store.Update(func(c *Config) error {
		c.AlwaysOnTop = !c.AlwaysOnTop
		return nil
	}); err != nil {
		log.Println("save always on top:", err)
	}
}

// SetNotificationPermission 記下使用者對網站通知的決定；存檔後由 OnSave 把新名單交給原生層。
func (a *App) SetNotificationPermission(origin string, granted bool) {
	if a.srv != nil && origin == a.srv.origin {
		a.mu.Lock()
		if a.localNotify == nil {
			a.localNotify = map[string]string{}
		}
		a.localNotify[origin] = NotifyDenied
		if granted {
			a.localNotify[origin] = NotifyGranted
		}
		a.mu.Unlock()
		platformSetNotifications(a, a.NotificationPermissions(a.store.Get().Notifications))
		return
	}
	state := NotifyDenied
	if granted {
		state = NotifyGranted
	}
	_, err := a.store.Update(func(c *Config) error {
		if c.Notifications == nil {
			c.Notifications = map[string]string{}
		}
		c.Notifications[origin] = state
		return nil
	})
	if err != nil {
		log.Println("save notification permission:", err)
	}
}

// NotificationPermissions 回傳要交給原生層的通知權限：偏好設定裡存的，加上這次執行期間內建頁面的決定。
// 內建頁面的來源是 127.0.0.1 加上每次啟動都不同的埠號，存進設定檔只會累積下次用不到的紀錄，所以只放記憶體。
func (a *App) NotificationPermissions(saved map[string]string) map[string]string {
	a.mu.Lock()
	defer a.mu.Unlock()
	if len(a.localNotify) == 0 {
		return saved
	}
	perms := maps.Clone(saved)
	if perms == nil {
		perms = map[string]string{}
	}
	maps.Copy(perms, a.localNotify)
	return perms
}

// ClearWebsiteData 清除 cookie、localStorage、IndexedDB、快取等網站資料，等原生層清完才回傳。
// 在 HTTP goroutine 上呼叫；原生操作丟回主執行緒。偏好設定（含網站通知權限）不受影響。
func (a *App) ClearWebsiteData() error {
	done := make(chan error, 1)
	a.view.Dispatch(func() {
		platformClearWebsiteData(a, func(err error) { done <- err })
	})
	select {
	case err := <-done:
		return err
	case <-time.After(15 * time.Second):
		return errors.New("清除逾時，請稍後再試")
	}
}

// TogglePip 切換 APP 層級的子母畫面：視窗縮小、置頂、跨桌面空間；設了子母畫面網址就同時換成該網址。
func (a *App) TogglePip(current string) {
	cfg := a.store.Get()
	a.mu.Lock()
	entering := !a.pip
	a.mu.Unlock()

	if !entering {
		a.rememberPipSize()
	}
	if !platformSetFloating(a, entering, cfg.PipWidth, cfg.PipHeight) {
		return
	}

	a.mu.Lock()
	a.pip = entering
	returnURL := a.pipReturnURL
	if entering {
		a.pipReturnURL = current
	} else {
		a.pipReturnURL = ""
	}
	a.mu.Unlock()

	if cfg.PipURL == "" {
		return
	}
	if entering {
		a.NavigateChecked(cfg.PipURL)
	} else {
		a.NavigateChecked(returnURL)
	}
}

// 子母畫面的尺寸限制（點）。上限跟偏好設定的欄位範圍一致，存回設定時才不會被重設成預設值。
const (
	pipScaleStep = 1.25
	pipMinWidth  = 240
	pipMinHeight = 160
	pipMaxSide   = 2000
)

// ScalePip 等比例放大或縮小子母畫面視窗，右下角不動；不在子母畫面模式時不做事。
func (a *App) ScalePip(factor float64) {
	if !a.InPip() {
		return
	}
	w, h, maxW, maxH, ok := platformFloatingGeometry(a)
	if !ok {
		return
	}
	nw, nh := scalePipSize(w, h, factor, maxW, maxH)
	platformResizeFloating(a, nw, nh)
}

// rememberPipSize 把使用者拖曳或縮放後的子母畫面大小存回偏好設定，下次進入時沿用。
func (a *App) rememberPipSize() {
	w, h, _, _, ok := platformFloatingGeometry(a)
	if !ok {
		return
	}
	_, err := a.store.Update(func(c *Config) error {
		c.PipWidth = int(math.Round(math.Min(math.Max(w, pipMinWidth), pipMaxSide)))
		c.PipHeight = int(math.Round(math.Min(math.Max(h, pipMinHeight), pipMaxSide)))
		return nil
	})
	if err != nil {
		log.Println("save pip size:", err)
	}
}

// WillTerminate 在 APP 結束前、視窗還原尺寸之前呼叫：在子母畫面中直接結束時，也記住拖曳後的大小。
func (a *App) WillTerminate() {
	if a.InPip() {
		a.rememberPipSize()
	}
}

// scalePipSize 回傳等比例縮放後的寬高，限制在最小尺寸與可用範圍（畫面大小、pipMaxSide）之間；
// 兩者衝突時（畫面比最小尺寸還小）以最小尺寸為準。
func scalePipSize(w, h, factor, maxW, maxH float64) (float64, float64) {
	if w <= 0 || h <= 0 {
		return w, h
	}
	maxW, maxH = math.Min(maxW, pipMaxSide), math.Min(maxH, pipMaxSide)
	s := math.Min(factor, math.Min(maxW/w, maxH/h))
	s = math.Max(s, math.Max(pipMinWidth/w, pipMinHeight/h))
	return math.Round(w * s), math.Round(h * s)
}

func (a *App) InPip() bool {
	a.mu.Lock()
	defer a.mu.Unlock()
	return a.pip
}

// dryExternal 由 debug 模式的 BROWSER_APP_DRY_EXTERNAL=1 開啟：只記錄要交給預設瀏覽器的網址，不真的開。
var dryExternal bool

func openExternal(target string) {
	if dryExternal {
		log.Println("[external]", target)
		return
	}
	platformOpenExternal(target)
}
