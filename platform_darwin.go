//go:build darwin

package main

/*
#cgo CFLAGS: -x objective-c -Wno-deprecated-declarations
#cgo LDFLAGS: -framework Cocoa -framework WebKit -framework UserNotifications
#include <stdlib.h>
#include "platform_darwin.h"
*/
import "C"

import (
	_ "embed"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"reflect"
	"runtime/cgo"
	"strings"
	"sync"
	"unsafe"
)

//go:embed docpip.js
var docPipJS string

//go:embed notify.js
var notifyJS string

// darwinView 是自建的 WKWebView 層（platform_darwin.m 的 ba_create 等函式），取代 webview_go，見 docs/adr/0015。
type darwinView struct{}

func newView(debug bool) (View, error) {
	name := C.CString(appName)
	defer C.free(unsafe.Pointer(name))
	flag := C.int(0)
	if debug {
		flag = 1
	}
	C.ba_create(flag, name, 1200, 800)
	return darwinView{}, nil
}

func (darwinView) Run() { C.ba_run() }

// Destroy 不做事：視窗與 APP 同生命週期，結束時由系統回收。
func (darwinView) Destroy() {}

func (darwinView) Terminate() { C.ba_terminate() }

func (darwinView) Navigate(url string) {
	s := C.CString(url)
	defer C.free(unsafe.Pointer(s))
	C.ba_navigate(s)
}

func (darwinView) Init(js string) {
	s := C.CString(js)
	defer C.free(unsafe.Pointer(s))
	C.ba_add_user_script(s)
}

func (darwinView) Eval(js string) {
	s := C.CString(js)
	defer C.free(unsafe.Pointer(s))
	C.ba_eval(s)
}

// Dispatch 把 f 丟到主執行緒執行；cgo.Handle 讓 C 端只需要保存一個整數。
func (darwinView) Dispatch(f func()) { C.ba_dispatch(C.uintptr_t(cgo.NewHandle(f))) }

//export goDispatch
func goDispatch(h C.uintptr_t) {
	handle := cgo.Handle(h)
	f := handle.Value().(func())
	handle.Delete()
	f()
}

var (
	bindMu   sync.Mutex
	bindings = map[string]reflect.Value{}
)

// Bind 只給 debug 驗收掛鉤用：網頁的 window.<name>(...args) 轉成 Go 函式呼叫。參數以 JSON 傳遞，不回傳值。
func (v darwinView) Bind(name string, f any) error {
	fn := reflect.ValueOf(f)
	if fn.Kind() != reflect.Func {
		return errors.New("Bind 只接受函式")
	}
	bindMu.Lock()
	bindings[name] = fn
	bindMu.Unlock()
	C.ba_bind_enable()
	n, _ := json.Marshal(name)
	v.Init(fmt.Sprintf("window[%s] = (...args) => { window.webkit.messageHandlers.baBind.postMessage(JSON.stringify({ name: %s, args })); return Promise.resolve(); };", n, n))
	return nil
}

//export goBindCall
func goBindCall(msg *C.char) {
	var m struct {
		Name string            `json:"name"`
		Args []json.RawMessage `json:"args"`
	}
	if err := json.Unmarshal([]byte(C.GoString(msg)), &m); err != nil {
		log.Println("bind:", err)
		return
	}
	bindMu.Lock()
	fn, ok := bindings[m.Name]
	bindMu.Unlock()
	if !ok {
		return
	}
	t := fn.Type()
	if len(m.Args) != t.NumIn() {
		log.Printf("bind %s: 需要 %d 個參數，收到 %d 個", m.Name, t.NumIn(), len(m.Args))
		return
	}
	in := make([]reflect.Value, t.NumIn())
	for i := range in {
		p := reflect.New(t.In(i))
		if err := json.Unmarshal(m.Args[i], p.Interface()); err != nil {
			log.Printf("bind %s 第 %d 個參數: %v", m.Name, i+1, err)
			return
		}
		in[i] = p.Elem()
	}
	fn.Call(in)
}

func platformSetup(a *App) {
	C.ba_setup()
	a.view.Init(docPipJS)
}

func platformStartupWindow(_ *App, maximized bool) {
	flag := C.int(0)
	if maximized {
		flag = 1
	}
	C.ba_startup_window(flag)
}

func platformOpenExternal(target string) {
	s := C.CString(target)
	defer C.free(unsafe.Pointer(s))
	C.ba_open_external(s)
}

func platformReload(*App)  { C.ba_reload() }
func platformBack(*App)    { C.ba_go_back() }
func platformForward(*App) { C.ba_go_forward() }

func platformSetFloating(_ *App, on bool, w, h int) bool {
	flag := C.int(0)
	if on {
		flag = 1
	}
	return C.ba_set_floating(flag, C.int(w), C.int(h)) != 0
}

func platformFloatingGeometry(*App) (w, h, maxW, maxH float64, ok bool) {
	var cw, ch, mw, mh C.double
	if C.ba_floating_geometry(&cw, &ch, &mw, &mh) == 0 {
		return 0, 0, 0, 0, false
	}
	return float64(cw), float64(ch), float64(mw), float64(mh), true
}

func platformResizeFloating(_ *App, w, h float64) { C.ba_resize_floating(C.double(w), C.double(h)) }

func platformAlert(title, msg string) {
	t, m := C.CString(title), C.CString(msg)
	defer C.free(unsafe.Pointer(t))
	defer C.free(unsafe.Pointer(m))
	C.ba_alert(t, m)
}

func platformDebugClick(x, y float64) { C.ba_debug_click(C.double(x), C.double(y)) }

func platformApplyTheme(_ *App, theme string) {
	mode := C.int(0)
	switch theme {
	case ThemeLight:
		mode = 1
	case ThemeDark:
		mode = 2
	}
	C.ba_set_appearance(mode)
}

func platformSetOnTop(_ *App, on bool) {
	flag := C.int(0)
	if on {
		flag = 1
	}
	C.ba_set_on_top(flag)
}

// platformSetNotifications 把各網站的通知權限交給原生層：發通知前檢查，並把名單寫進注入每頁的 notify.js。
func platformSetNotifications(_ *App, perms map[string]string) {
	if perms == nil {
		perms = map[string]string{}
	}
	// encoding/json 會把 <、>、&、U+2028 跳脫，直接嵌進 JS 原始碼是安全的。
	data, _ := json.Marshal(perms)
	script := strings.Replace(notifyJS, "__BA_NOTIFY_PERMISSIONS__", string(data), 1)
	p, s := C.CString(string(data)), C.CString(script)
	defer C.free(unsafe.Pointer(p))
	defer C.free(unsafe.Pointer(s))
	C.ba_set_notifications(p, s)
}

func currentURL() string {
	p := C.ba_current_url()
	if p == nil {
		return ""
	}
	defer C.free(unsafe.Pointer(p))
	return C.GoString(p)
}

//export goDecideNavigation
func goDecideNavigation(target, current *C.char, kind C.int) C.int {
	if theApp == nil {
		return 0
	}
	if theApp.HandleNavigation(C.GoString(target), C.GoString(current), NavKind(kind)) {
		return 1
	}
	return 0
}

//export goMenuCommand
func goMenuCommand(cmd C.int) {
	if theApp == nil {
		return
	}
	theApp.Command(Command(cmd), currentURL())
}

//export goLoadFailed
func goLoadFailed(failed *C.char) {
	if theApp == nil {
		return
	}
	theApp.HandleLoadFailed(C.GoString(failed))
}

//export goNotifyDecided
func goNotifyDecided(origin *C.char, granted C.int) {
	if theApp == nil {
		return
	}
	theApp.SetNotificationPermission(C.GoString(origin), granted != 0)
}

//export goWillTerminate
func goWillTerminate() {
	if theApp == nil {
		return
	}
	theApp.WillTerminate()
}

// clearDataDone 是進行中的清除網站資料完成回呼；只在主執行緒讀寫。
var clearDataDone func(error)

func platformClearWebsiteData(_ *App, done func(error)) {
	if clearDataDone != nil {
		done(errors.New("正在清除，請稍候"))
		return
	}
	clearDataDone = done
	C.ba_clear_website_data()
}

// WKWebsiteDataStore 的完成回呼在主執行緒上執行。
//
//export goWebsiteDataCleared
func goWebsiteDataCleared() {
	done := clearDataDone
	clearDataDone = nil
	if done != nil {
		done(nil)
	}
}
