package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"maps"
	"net"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
)

const appName = "Localcove"

// 換頁政策：all 任何點連結換頁都交給預設瀏覽器；cross-origin 只有跨網域才交出去。
const (
	NavPolicyAll         = "all"
	NavPolicyCrossOrigin = "cross-origin"
)

// 開啟時的視窗：maximized 鋪滿螢幕可用範圍（保留選單列與 Dock／工作列）；normal 一般視窗（macOS 會還原上次的位置與大小）。
const (
	WindowMaximized = "maximized"
	WindowNormal    = "normal"
)

// 外觀：auto 跟隨系統；light、dark 固定淺色或深色（APP 視窗、內建頁面，以及網頁的 prefers-color-scheme）。
const (
	ThemeAuto  = "auto"
	ThemeLight = "light"
	ThemeDark  = "dark"
)

// 白名單以外的網址：external 使用者點擊時交給預設瀏覽器、其他情況顯示封鎖頁；block 一律顯示封鎖頁。
const (
	AllowlistExternal = "external"
	AllowlistBlock    = "block"
)

// Config 是存在使用者設定目錄的偏好設定（macOS：~/Library/Application Support/Localcove/config.json）。
type Config struct {
	HomeURL   string `json:"homeURL"`
	NavPolicy string `json:"navPolicy"`
	// PipURL 選填：進入子母畫面模式時改載入的網址（例如網頁自己的精簡版 ?pip=1），空字串代表沿用目前頁面。
	PipURL string `json:"pipURL"`
	// PipWidth/PipHeight 是子母畫面視窗大小（點）。
	PipWidth  int `json:"pipWidth"`
	PipHeight int `json:"pipHeight"`
	// StartupWindow 是開啟 APP 時的視窗大小，見 WindowMaximized、WindowNormal。
	StartupWindow string `json:"startupWindow"`
	// AlwaysOnTop 讓 APP 視窗浮在其他 APP 的視窗上，存檔後立即套用。
	AlwaysOnTop bool `json:"alwaysOnTop"`
	// Theme 是外觀，見 ThemeAuto、ThemeLight、ThemeDark。
	Theme string `json:"theme"`
	// Allowlist、Blocklist 是網址名單，一行一條規則（語法見 urlrules.go），# 開頭為註解。白名單空白代表不限制。
	Allowlist     []string `json:"allowlist"`
	Blocklist     []string `json:"blocklist"`
	AllowlistMode string   `json:"allowlistMode"`
	// Notifications 記住各網站的通知權限：key 是網站來源（例如 https://example.com），值是 granted 或 denied。目前只有 macOS 用到。
	Notifications map[string]string `json:"notifications"`
}

func defaultConfig() Config {
	return Config{
		HomeURL:   "http://localhost:4546",
		NavPolicy: NavPolicyCrossOrigin,
		PipWidth:  480,
		PipHeight: 320,

		StartupWindow: WindowMaximized,
		Theme:         ThemeAuto,
		Allowlist:     []string{},
		Blocklist:     []string{},
		AllowlistMode: AllowlistExternal,
		Notifications: map[string]string{},
	}
}

type ConfigStore struct {
	mu   sync.RWMutex
	path string
	cfg  Config
	// onSave 在每次存檔成功後呼叫（可能在 HTTP goroutine 上），用來立即套用外觀。
	onSave func(Config)

	// saveMu 讓「讀目前設定、改、寫檔」整段串行：HTTP goroutine 與主執行緒都會存檔，而且共用同一個暫存檔。
	saveMu sync.Mutex
}

func (s *ConfigStore) OnSave(f func(Config)) {
	s.mu.Lock()
	s.onSave = f
	s.mu.Unlock()
}

func configDir() (string, error) {
	base, err := os.UserConfigDir()
	if err != nil {
		return "", err
	}
	return filepath.Join(base, appName), nil
}

func loadConfigStore() (*ConfigStore, error) {
	dir, err := configDir()
	if err != nil {
		return nil, err
	}
	s := &ConfigStore{path: filepath.Join(dir, "config.json"), cfg: defaultConfig()}
	data, err := os.ReadFile(s.path)
	if errors.Is(err, os.ErrNotExist) {
		return s, nil
	}
	if err != nil {
		return nil, err
	}
	loaded := defaultConfig()
	err = json.Unmarshal(data, &loaded)
	if err == nil {
		loaded, err = normalizeConfig(loaded)
	}
	if err != nil {
		// 設定檔壞掉時退回預設值，不讓 APP 開不起來；原檔先備份，下次存檔才不會把它蓋掉。
		log.Println("config.json 無法使用，改用預設值並備份成 config.json.bak：", err)
		if werr := os.WriteFile(s.path+".bak", data, 0o644); werr != nil {
			log.Println("backup config:", werr)
		}
		return s, nil
	}
	s.cfg = loaded
	return s, nil
}

func (s *ConfigStore) Get() Config {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.cfg
}

// Save 以 c 整份取代目前設定。只改部分欄位時用 Update，才不會蓋掉同時間別處的修改。
func (s *ConfigStore) Save(c Config) (Config, error) {
	s.saveMu.Lock()
	defer s.saveMu.Unlock()
	return s.save(c)
}

// Update 以目前設定為底交給 f 修改後存檔，讀與寫之間不會插進其他存檔。f 拿到的 Notifications 是複本，可以直接改；
// f 回傳錯誤就不存檔。
func (s *ConfigStore) Update(f func(*Config) error) (Config, error) {
	s.saveMu.Lock()
	defer s.saveMu.Unlock()
	c := s.Get()
	c.Notifications = maps.Clone(c.Notifications)
	if err := f(&c); err != nil {
		return Config{}, err
	}
	return s.save(c)
}

// mergeConfigJSON 把請求有帶的欄位蓋到 c 上，沒帶的維持目前設定；設定頁開著時從選單切換置頂、子母畫面記住大小，才不會被頁面上的舊值蓋掉。
// notifications 有帶就整份取代，設定頁移除網站才會生效。
func mergeConfigJSON(c *Config, body []byte) error {
	saved := c.Notifications
	c.Notifications = nil
	if err := json.Unmarshal(body, c); err != nil {
		return errors.New("格式錯誤")
	}
	if c.Notifications == nil {
		c.Notifications = saved
	}
	return nil
}

func (s *ConfigStore) save(c Config) (Config, error) {
	c, err := normalizeConfig(c)
	if err != nil {
		return Config{}, err
	}
	data, err := json.MarshalIndent(c, "", "  ")
	if err != nil {
		return Config{}, err
	}
	if err := os.MkdirAll(filepath.Dir(s.path), 0o755); err != nil {
		return Config{}, err
	}
	// 先寫暫存檔再改名，避免寫到一半當機留下半個 JSON。
	tmp := s.path + ".tmp"
	if err := os.WriteFile(tmp, data, 0o644); err != nil {
		return Config{}, err
	}
	if err := os.Rename(tmp, s.path); err != nil {
		return Config{}, err
	}
	s.mu.Lock()
	s.cfg = c
	onSave := s.onSave
	s.mu.Unlock()
	if onSave != nil {
		onSave(c)
	}
	return c, nil
}

func normalizeConfig(c Config) (Config, error) {
	home, err := normalizeWebURL(c.HomeURL, true)
	if err != nil {
		return Config{}, fmt.Errorf("首頁網址：%w", err)
	}
	c.HomeURL = home
	if c.PipURL != "" {
		pip, err := normalizeWebURL(c.PipURL, false)
		if err != nil {
			return Config{}, fmt.Errorf("子母畫面網址：%w", err)
		}
		c.PipURL = pip
	}
	if c.NavPolicy != NavPolicyAll {
		c.NavPolicy = NavPolicyCrossOrigin
	}
	if c.StartupWindow != WindowNormal {
		c.StartupWindow = WindowMaximized
	}
	d := defaultConfig()
	if c.PipWidth < pipMinWidth || c.PipWidth > pipMaxSide {
		c.PipWidth = d.PipWidth
	}
	if c.PipHeight < pipMinHeight || c.PipHeight > pipMaxSide {
		c.PipHeight = d.PipHeight
	}

	if c.Theme != ThemeLight && c.Theme != ThemeDark {
		c.Theme = ThemeAuto
	}
	if c.AllowlistMode != AllowlistBlock {
		c.AllowlistMode = AllowlistExternal
	}
	if c.Allowlist, err = normalizeURLList(c.Allowlist); err != nil {
		return Config{}, fmt.Errorf("白名單%w", err)
	}
	if c.Blocklist, err = normalizeURLList(c.Blocklist); err != nil {
		return Config{}, fmt.Errorf("黑名單%w", err)
	}
	c.Notifications = normalizeNotifications(c.Notifications)
	// 首頁與子母畫面網址被名單擋下時不給存，否則開 APP 就是封鎖頁。
	for _, f := range []struct{ name, url string }{{"首頁網址", c.HomeURL}, {"子母畫面網址", c.PipURL}} {
		if f.url == "" {
			continue
		}
		switch reason, rule := listBlockReason(f.url, c); reason {
		case reasonBlocklist:
			return Config{}, fmt.Errorf("%s被黑名單「%s」擋下", f.name, rule)
		case reasonAllowlist, reasonAllowlistExternal:
			return Config{}, fmt.Errorf("%s不在白名單內", f.name)
		}
	}
	return c, nil
}

// normalizeWebURL 只接受 http/https；使用者省略 scheme 時補上 https://（本機與區網位址補 http://）。
func normalizeWebURL(raw string, required bool) (string, error) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		if required {
			return "", errors.New("不可空白")
		}
		return "", nil
	}
	if !strings.Contains(raw, "://") {
		if isLocalHost(raw) {
			raw = "http://" + raw
		} else {
			raw = "https://" + raw
		}
	}
	u, err := url.Parse(raw)
	if err != nil {
		return "", errors.New("格式不正確")
	}
	if u.Scheme != "http" && u.Scheme != "https" {
		return "", errors.New("只支援 http 或 https")
	}
	if u.Host == "" {
		return "", errors.New("缺少主機名稱")
	}
	return u.String(), nil
}

// isLocalHost 判斷沒寫 scheme 的網址是不是指向本機或區網（localhost、*.local、迴路與私有 IP），這類位址多半沒有 HTTPS。
func isLocalHost(raw string) bool {
	u, err := url.Parse("http://" + raw)
	if err != nil {
		return false
	}
	host := strings.ToLower(u.Hostname())
	if host == "localhost" || strings.HasSuffix(host, ".localhost") || strings.HasSuffix(host, ".local") {
		return true
	}
	ip := net.ParseIP(host)
	return ip != nil && (ip.IsLoopback() || ip.IsPrivate())
}

// 網站通知權限的值。沒有記錄代表還沒問過（網頁看到的是 default）。
const (
	NotifyGranted = "granted"
	NotifyDenied  = "denied"
)

// normalizeNotifications 只留 key 是 http/https 網站來源（不含路徑）、值是 granted 或 denied 的項目；一律回傳新的 map，不跟呼叫端共用。
func normalizeNotifications(in map[string]string) map[string]string {
	out := make(map[string]string, len(in))
	for origin, state := range in {
		if state != NotifyGranted && state != NotifyDenied {
			continue
		}
		u, err := url.Parse(origin)
		if err != nil || (u.Scheme != "http" && u.Scheme != "https") || u.Host == "" || originOf(u) != origin {
			continue
		}
		out[origin] = state
	}
	return out
}
