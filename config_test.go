package main

import (
	"os"
	"path/filepath"
	"testing"
)

func newTestStore(t *testing.T, c Config) *ConfigStore {
	t.Helper()
	s := &ConfigStore{path: filepath.Join(t.TempDir(), "config.json"), cfg: defaultConfig()}
	if _, err := s.Save(c); err != nil {
		t.Fatal(err)
	}
	return s
}

// 設定頁只送改過的欄位：沒帶的（例如選單剛切換的置頂、子母畫面記住的大小）要維持目前設定。
func TestUpdateMergeKeepsFieldsNotSent(t *testing.T) {
	base := defaultConfig()
	base.AlwaysOnTop = true
	base.PipWidth = 600
	base.Notifications = map[string]string{"https://example.com": NotifyGranted}
	s := newTestStore(t, base)

	got, err := s.Update(func(c *Config) error { return mergeConfigJSON(c, []byte(`{"homeURL":"example.org","theme":"dark"}`)) })
	if err != nil {
		t.Fatal(err)
	}
	if got.HomeURL != "https://example.org" || got.Theme != ThemeDark {
		t.Errorf("有帶的欄位沒套用：%+v", got)
	}
	if !got.AlwaysOnTop || got.PipWidth != 600 || got.Notifications["https://example.com"] != NotifyGranted {
		t.Errorf("沒帶的欄位被改掉了：%+v", got)
	}
}

// notifications 有帶就整份取代，設定頁移除網站才會生效；store 原本的 map 不能被改到。
func TestUpdateMergeReplacesNotifications(t *testing.T) {
	base := defaultConfig()
	base.Notifications = map[string]string{"https://a.example": NotifyGranted, "https://b.example": NotifyDenied}
	s := newTestStore(t, base)
	before := s.Get().Notifications

	got, err := s.Update(func(c *Config) error {
		return mergeConfigJSON(c, []byte(`{"notifications":{"https://b.example":"denied"}}`))
	})
	if err != nil {
		t.Fatal(err)
	}
	if len(got.Notifications) != 1 || got.Notifications["https://b.example"] != NotifyDenied {
		t.Errorf("notifications 應整份取代：%v", got.Notifications)
	}
	if len(before) != 2 {
		t.Errorf("舊設定的 map 被改到了：%v", before)
	}
}

// 驗證失敗或格式錯誤時不存檔，目前設定不變。
func TestUpdateMergeRejects(t *testing.T) {
	s := newTestStore(t, defaultConfig())
	for _, body := range []string{`{"homeURL":"ftp://x"}`, `{"homeURL":`, `{"pipWidth":"wide"}`} {
		if _, err := s.Update(func(c *Config) error { return mergeConfigJSON(c, []byte(body)) }); err == nil {
			t.Errorf("%s 應該失敗", body)
		}
	}
	if got := s.Get(); got.HomeURL != defaultConfig().HomeURL || got.PipWidth != defaultConfig().PipWidth {
		t.Errorf("失敗後設定被改到了：%+v", got)
	}
}

// 設定檔壞掉時退回預設值，原檔備份成 .bak，下次存檔才不會把使用者的設定整份蓋掉。
func TestLoadConfigStoreBacksUpBrokenFile(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(home, ".config"))
	dir, err := configDir()
	if err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		t.Fatal(err)
	}
	broken := []byte(`{"homeURL":"ftp://nope"}`)
	if err := os.WriteFile(filepath.Join(dir, "config.json"), broken, 0o644); err != nil {
		t.Fatal(err)
	}
	s, err := loadConfigStore()
	if err != nil {
		t.Fatal(err)
	}
	if s.Get().HomeURL != defaultConfig().HomeURL {
		t.Errorf("應退回預設值：%+v", s.Get())
	}
	if bak, err := os.ReadFile(filepath.Join(dir, "config.json.bak")); err != nil || string(bak) != string(broken) {
		t.Errorf("備份內容不對：%q, %v", bak, err)
	}
}

func TestNormalizeWebURLLocalHosts(t *testing.T) {
	cases := map[string]string{
		"Localhost:3000":        "http://Localhost:3000",
		"app.localhost:3000":    "http://app.localhost:3000",
		"192.168.1.10:8080/x":   "http://192.168.1.10:8080/x",
		"10.0.0.2":              "http://10.0.0.2",
		"nas.local":             "http://nas.local",
		"[::1]:5173":            "http://[::1]:5173",
		"localhostfoo.com":      "https://localhostfoo.com",
		"127.0.0.1.example.com": "https://127.0.0.1.example.com",
		"8.8.8.8":               "https://8.8.8.8",
	}
	for in, want := range cases {
		if got, err := normalizeWebURL(in, true); err != nil || got != want {
			t.Errorf("normalizeWebURL(%q) = %q, %v; want %q", in, got, err, want)
		}
	}
}
