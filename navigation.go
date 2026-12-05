package main

import (
	"net/url"
	"strings"
)

// NavKind 是觸發導覽的來源，macOS 由 WKNavigationAction 對應，Windows 由注入的 bridge.js 回報。
type NavKind int

const (
	NavOther     NavKind = iota // 表單送出、重新導向、JS 改 location、上一頁等：留在 APP 內
	NavLink                     // 使用者點連結換頁
	NavNewWindow                // target=_blank、window.open
	NavFrame                    // iframe 內的導覽：只套白名單與黑名單，不交給預設瀏覽器
)

type NavDecision int

const (
	NavAllow    NavDecision = iota // 在 APP 內載入
	NavExternal                    // 取消並交給系統預設瀏覽器（或對應的 APP）
)

// 這些 scheme 由 webview 自己處理；其餘（mailto:、tel:、vscode: 等）一律交給系統。
var inAppSchemes = map[string]bool{"http": true, "https": true, "about": true, "data": true, "blob": true}

// decideNavigation 是單頁瀏覽器的核心規則：只有「首頁所在的這一頁」留在 APP 內，換頁與開新視窗交給預設瀏覽器。
// localOrigin 是 APP 內建頁面（偏好設定、離線時鐘）的來源，這些頁面進出都放行。
func decideNavigation(target, current string, kind NavKind, policy, localOrigin string) NavDecision {
	t, err := url.Parse(target)
	if err != nil {
		return NavAllow
	}
	scheme := strings.ToLower(t.Scheme)
	if !inAppSchemes[scheme] {
		return NavExternal
	}
	if scheme != "http" && scheme != "https" {
		return NavAllow
	}
	if originOf(t) == localOrigin {
		return NavAllow
	}
	switch kind {
	case NavNewWindow:
		return NavExternal
	case NavLink:
		c, err := url.Parse(current)
		if err != nil || c.Scheme == "" || originOf(c) == localOrigin {
			return NavAllow
		}
		if sameDocument(t, c) {
			return NavAllow
		}
		if policy == NavPolicyAll || originOf(t) != originOf(c) {
			return NavExternal
		}
		return NavAllow
	default:
		return NavAllow
	}
}

func originOf(u *url.URL) string {
	return strings.ToLower(u.Scheme) + "://" + strings.ToLower(u.Host)
}

// sameDocument 判斷只差在 #fragment 的連結（頁內錨點）——這不算換頁。
func sameDocument(a, b *url.URL) bool {
	x, y := *a, *b
	x.Fragment, y.Fragment = "", ""
	x.RawFragment, y.RawFragment = "", ""
	return x.String() == y.String()
}

// externalAllowed 限制交給系統開啟的 scheme，避免網頁自動跳轉去開 file: 或任意本機程式。
// 自訂 scheme（vscode:、slack: 等）只在使用者點擊時放行。
func externalAllowed(raw string, userInitiated bool) bool {
	u, err := url.Parse(raw)
	if err != nil || u.Scheme == "" {
		return false
	}
	switch strings.ToLower(u.Scheme) {
	case "http", "https", "mailto", "tel":
		return true
	case "file", "javascript", "data", "blob", "about":
		return false
	}
	return userInitiated
}
