package main

import (
	"net/url"
	"testing"
)

func TestURLPatternMatch(t *testing.T) {
	cases := []struct {
		pattern string
		yes     []string
		no      []string
	}{
		{"example.com",
			[]string{"https://example.com", "http://example.com/a/b?x=1", "https://EXAMPLE.com./"},
			[]string{"https://www.example.com", "https://example.com.evil.net", "https://notexample.com"}},
		{"*.example.com",
			[]string{"https://a.example.com/x"},
			[]string{"https://example.com", "https://a.b.example.com"}},
		{"**.example.com",
			[]string{"https://example.com", "https://a.example.com", "https://a.b.example.com/x"},
			[]string{"https://badexample.com", "https://example.com.evil.net"}},
		{"api.*.example.com",
			[]string{"https://api.tw.example.com"},
			[]string{"https://api.example.com", "https://api.a.b.example.com"}},
		{"localhost:4546",
			[]string{"http://localhost:4546/", "http://localhost:4546/a?b=1"},
			[]string{"http://localhost:4547/", "http://localhost/"}},
		{"example.com:443",
			[]string{"https://example.com/"},
			[]string{"http://example.com/"}},
		{"example.com:*",
			[]string{"http://example.com:8080/", "https://example.com/"},
			nil},
		{"https://example.com",
			[]string{"https://example.com/"},
			[]string{"http://example.com/"}},
		{"*://example.com",
			[]string{"http://example.com/", "https://example.com/"},
			nil},
		{"example.com/",
			[]string{"https://example.com", "https://example.com/?q=1"},
			[]string{"https://example.com/a"}},
		{"example.com/docs/*",
			[]string{"https://example.com/docs/a", "https://example.com/docs/"},
			[]string{"https://example.com/docs", "https://example.com/docs/a/b"}},
		{"example.com/docs/**",
			[]string{"https://example.com/docs", "https://example.com/docs/", "https://example.com/docs/a/b"},
			[]string{"https://example.com/docsx", "https://example.com/doc"}},
		{"example.com/**/edit",
			[]string{"https://example.com/a/edit", "https://example.com/a/b/edit"},
			[]string{"https://example.com/edit", "https://example.com/a/edit/x"}},
		{"example.com/*.pdf",
			[]string{"https://example.com/a.pdf"},
			[]string{"https://example.com/a/b.pdf"}},
		{"example.com/中文/**",
			[]string{"https://example.com/%E4%B8%AD%E6%96%87/a"},
			nil},
		{"example.com/search?q=*",
			[]string{"https://example.com/search?q=go", "https://example.com/search?lang=zh&q="},
			[]string{"https://example.com/search", "https://example.com/search?query=go"}},
		{"example.com/watch?v=abc&list=*",
			[]string{"https://example.com/watch?list=L1&v=abc", "https://example.com/watch?v=abc&t=3&list=L1"},
			[]string{"https://example.com/watch?v=abc", "https://example.com/watch?v=abd&list=L1"}},
		{"example.com/?q=*bad*",
			[]string{"https://example.com/?q=so%20bad%20word", "https://example.com/?q=bad"},
			[]string{"https://example.com/?q=good", "https://example.com/a?q=bad"}},
		{"example.com?debug",
			[]string{"https://example.com/any/path?debug", "https://example.com/?debug=1"},
			[]string{"https://example.com/?nodebug=1"}},
		{"example.com?utm_*=*",
			[]string{"https://example.com/?utm_source=x"},
			[]string{"https://example.com/?ref=x"}},
		{"[::1]:8080",
			[]string{"http://[::1]:8080/"},
			[]string{"http://[::1]:8081/"}},
		{"example.com#frag",
			[]string{"https://example.com/a"},
			nil},
	}
	for _, c := range cases {
		p, err := parseURLPattern(c.pattern)
		if err != nil {
			t.Errorf("parseURLPattern(%q): %v", c.pattern, err)
			continue
		}
		for _, raw := range c.yes {
			if u, _ := url.Parse(raw); !p.match(u) {
				t.Errorf("%q 應該符合 %q", c.pattern, raw)
			}
		}
		for _, raw := range c.no {
			if u, _ := url.Parse(raw); p.match(u) {
				t.Errorf("%q 不應該符合 %q", c.pattern, raw)
			}
		}
	}
}

func TestParseURLPatternInvalid(t *testing.T) {
	for _, bad := range []string{"", "ftp://example.com", "example.com:abc", "/path-only", "[::1", "user@example.com", "example.com?=1", "example.com/%zz"} {
		if _, err := parseURLPattern(bad); err == nil {
			t.Errorf("parseURLPattern(%q) 應該失敗", bad)
		}
	}
}

func TestNormalizeURLList(t *testing.T) {
	got, err := normalizeURLList([]string{"", "  # 註解  ", " example.com ", "   "})
	if err != nil || len(got) != 2 || got[0] != "# 註解" || got[1] != "example.com" {
		t.Fatalf("normalizeURLList = %q, %v", got, err)
	}
	if _, err := normalizeURLList([]string{"example.com", "", "ftp://x"}); err == nil || err.Error() != "第 3 行「ftp://x」：scheme 只支援 http、https 或 *" {
		t.Fatalf("錯誤訊息要指出行號與規則，got %v", err)
	}
}

func TestListBlockReason(t *testing.T) {
	cfg := Config{
		Allowlist:     []string{"# 公司網站", "**.example.com", "localhost:4546"},
		Blocklist:     []string{"example.com/admin/**", "**.example.com?debug"},
		AllowlistMode: AllowlistExternal,
	}
	cases := []struct {
		target, reason, rule string
	}{
		{"https://www.example.com/docs", "", ""},
		{"http://localhost:4546/", "", ""},
		{"https://example.com/admin", reasonBlocklist, "example.com/admin/**"},
		{"https://a.example.com/?debug=1", reasonBlocklist, "**.example.com?debug"},
		{"https://other.net/", reasonAllowlistExternal, ""},
		{"mailto:a@other.net", "", ""},
		{"about:blank", "", ""},
	}
	for _, c := range cases {
		if reason, rule := listBlockReason(c.target, cfg); reason != c.reason || rule != c.rule {
			t.Errorf("listBlockReason(%q) = %q, %q; want %q, %q", c.target, reason, rule, c.reason, c.rule)
		}
	}

	cfg.AllowlistMode = AllowlistBlock
	if reason, _ := listBlockReason("https://other.net/", cfg); reason != reasonAllowlist {
		t.Errorf("一律封鎖模式應回 %q，got %q", reasonAllowlist, reason)
	}

	// 白名單只有註解等於沒有白名單，不限制。
	cfg.Allowlist = []string{"# 尚未設定"}
	if reason, _ := listBlockReason("https://other.net/", cfg); reason != "" {
		t.Errorf("白名單沒有規則時不應限制，got %q", reason)
	}
}

func TestNormalizeConfigLists(t *testing.T) {
	c, err := normalizeConfig(Config{HomeURL: "localhost:4546", Theme: "sepia", AllowlistMode: "x"})
	if err != nil || c.Theme != ThemeAuto || c.AllowlistMode != AllowlistExternal {
		t.Fatalf("預設值 = %q %q, %v", c.Theme, c.AllowlistMode, err)
	}
	if _, err := normalizeConfig(Config{HomeURL: "localhost:4546", Blocklist: []string{"localhost"}}); err == nil {
		t.Error("首頁被黑名單擋下時不應能存檔")
	}
	if _, err := normalizeConfig(Config{HomeURL: "localhost:4546", Allowlist: []string{"example.com"}}); err == nil {
		t.Error("首頁不在白名單時不應能存檔")
	}
	if _, err := normalizeConfig(Config{HomeURL: "localhost:4546", PipURL: "https://pip.example.net", Allowlist: []string{"localhost"}}); err == nil {
		t.Error("子母畫面網址不在白名單時不應能存檔")
	}
	if _, err := normalizeConfig(Config{HomeURL: "localhost:4546", Allowlist: []string{"bad:port"}}); err == nil {
		t.Error("白名單規則錯誤時不應能存檔")
	}
}
