package main

import (
	"maps"
	"testing"
)

func TestDecideNavigation(t *testing.T) {
	const local = "http://127.0.0.1:50000"
	const home = "http://localhost:4546/"
	cases := []struct {
		name    string
		target  string
		current string
		kind    NavKind
		policy  string
		want    NavDecision
	}{
		{"同網站換頁，cross-origin 政策留在 APP", "http://localhost:4546/other", home, NavLink, NavPolicyCrossOrigin, NavAllow},
		{"同網站換頁，all 政策交出去", "http://localhost:4546/other", home, NavLink, NavPolicyAll, NavExternal},
		{"跨網站換頁一律交出去", "https://example.com/", home, NavLink, NavPolicyCrossOrigin, NavExternal},
		{"頁內錨點不算換頁", "http://localhost:4546/#top", home, NavLink, NavPolicyAll, NavAllow},
		{"開新視窗一律交出去", "http://localhost:4546/other", home, NavNewWindow, NavPolicyCrossOrigin, NavExternal},
		{"表單送出與重新導向留在 APP", "https://sso.example.com/login", home, NavOther, NavPolicyAll, NavAllow},
		{"自訂 scheme 交給系統", "vscode://file/tmp/a.txt", home, NavLink, NavPolicyCrossOrigin, NavExternal},
		{"about:blank 留在 APP", "about:blank", home, NavOther, NavPolicyAll, NavAllow},
		{"APP 內建頁面放行", local + "/settings.html", home, NavLink, NavPolicyAll, NavAllow},
		{"從內建頁面點去首頁放行", home, local + "/offline.html", NavLink, NavPolicyAll, NavAllow},
		{"第一次載入（沒有目前網址）放行", home, "", NavLink, NavPolicyAll, NavAllow},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			if got := decideNavigation(c.target, c.current, c.kind, c.policy, local); got != c.want {
				t.Fatalf("decideNavigation(%q, %q) = %v, want %v", c.target, c.current, got, c.want)
			}
		})
	}
}

func TestExternalAllowed(t *testing.T) {
	cases := []struct {
		url  string
		user bool
		want bool
	}{
		{"https://example.com", false, true},
		{"mailto:a@example.com", false, true},
		{"vscode://file/a", true, true},
		{"vscode://file/a", false, false},
		{"file:///etc/passwd", true, false},
		{"javascript:alert(1)", true, false},
	}
	for _, c := range cases {
		if got := externalAllowed(c.url, c.user); got != c.want {
			t.Errorf("externalAllowed(%q, %v) = %v, want %v", c.url, c.user, got, c.want)
		}
	}
}

func TestNormalizeWebURL(t *testing.T) {
	cases := map[string]string{
		"localhost:4546":      "http://localhost:4546",
		"example.com/path":    "https://example.com/path",
		" https://a.example ": "https://a.example",
	}
	for in, want := range cases {
		got, err := normalizeWebURL(in, true)
		if err != nil || got != want {
			t.Errorf("normalizeWebURL(%q) = %q, %v; want %q", in, got, err, want)
		}
	}
	for _, bad := range []string{"", "ftp://example.com", "file:///tmp"} {
		if _, err := normalizeWebURL(bad, true); err == nil {
			t.Errorf("normalizeWebURL(%q) 應該失敗", bad)
		}
	}
}

func TestScalePipSize(t *testing.T) {
	cases := []struct {
		name                string
		w, h, f, maxW, maxH float64
		wantW, wantH        float64
	}{
		{"放大", 480, 320, 1.25, 1800, 1100, 600, 400},
		{"縮小", 480, 320, 0.8, 1800, 1100, 384, 256},
		{"放大到畫面邊界就停，維持比例", 1600, 800, 1.25, 1800, 1100, 1800, 900},
		{"縮小到最小尺寸就停，維持比例", 300, 200, 0.8, 1800, 1100, 240, 160},
		{"超大螢幕也不超過設定欄位上限", 1800, 900, 1.25, 4000, 3000, 2000, 1000},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			if w, h := scalePipSize(c.w, c.h, c.f, c.maxW, c.maxH); w != c.wantW || h != c.wantH {
				t.Fatalf("scalePipSize = %vx%v, want %vx%v", w, h, c.wantW, c.wantH)
			}
		})
	}
}

func TestNormalizeConfigStartupWindow(t *testing.T) {
	for in, want := range map[string]string{"": WindowMaximized, "normal": WindowNormal, "fullscreen": WindowMaximized} {
		c, err := normalizeConfig(Config{HomeURL: "localhost:4546", StartupWindow: in})
		if err != nil || c.StartupWindow != want {
			t.Errorf("StartupWindow %q → %q, %v; want %q", in, c.StartupWindow, err, want)
		}
	}
}

func TestNormalizeConfigNotifications(t *testing.T) {
	c, err := normalizeConfig(Config{HomeURL: "localhost:4546", Notifications: map[string]string{
		"https://example.com":      NotifyGranted,
		"http://localhost:4546":    NotifyDenied,
		"https://example.com/path": NotifyGranted,
		"https://Example.org":      NotifyGranted,
		"file:///tmp":              NotifyGranted,
		"https://example.net":      "default",
	}})
	want := map[string]string{"https://example.com": NotifyGranted, "http://localhost:4546": NotifyDenied}
	if err != nil || !maps.Equal(c.Notifications, want) {
		t.Errorf("Notifications → %v, %v; want %v", c.Notifications, err, want)
	}
}
