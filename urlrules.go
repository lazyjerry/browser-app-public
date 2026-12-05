package main

import (
	"errors"
	"fmt"
	"net/url"
	"regexp"
	"strings"
)

// 網址名單（白名單、黑名單）的一條規則，語法：[scheme://]網域[:埠][/路徑][?參數]，詳見 docs/adr/0012。
//   - 網域：* 比對一段（不跨「.」），** 跨任意段；開頭的「**.」也比對沒有子網域的本身。
//   - 路徑：* 不跨「/」，** 跨任意層；結尾的「/**」也比對不帶這一層的本身。省略代表任何路徑。
//   - 參數：用 & 分隔的 key 或 key=value，每一條都要有對應的參數（順序不拘）；* 與 ** 比對任意字元。省略代表任何參數。
type urlPattern struct {
	scheme string // 空字串代表 http、https 都可以
	host   *regexp.Regexp
	port   string         // 空字串代表任何埠
	path   *regexp.Regexp // nil 代表任何路徑
	query  []queryCond
}

type queryCond struct {
	key   *regexp.Regexp
	value *regexp.Regexp // nil 代表只要有這個參數
}

func parseURLPattern(raw string) (urlPattern, error) {
	var p urlPattern
	s := strings.TrimSpace(raw)
	if i := strings.Index(s, "://"); i >= 0 {
		p.scheme = strings.ToLower(s[:i])
		switch p.scheme {
		case "*":
			p.scheme = ""
		case "http", "https":
		default:
			return p, errors.New("scheme 只支援 http、https 或 *")
		}
		s = s[i+3:]
	}
	if i := strings.IndexByte(s, '#'); i >= 0 {
		s = s[:i]
	}
	query, hasQuery := "", false
	if i := strings.IndexByte(s, '?'); i >= 0 {
		s, query, hasQuery = s[:i], s[i+1:], true
	}
	hostport, path := s, ""
	if i := strings.IndexByte(s, '/'); i >= 0 {
		hostport, path = s[:i], s[i:]
	}

	host := hostport
	if strings.HasPrefix(hostport, "[") {
		end := strings.IndexByte(hostport, ']')
		if end < 0 {
			return p, errors.New("IPv6 位址缺少「]」")
		}
		host = hostport[1:end]
		if rest := hostport[end+1:]; rest != "" {
			if !strings.HasPrefix(rest, ":") {
				return p, errors.New("網域格式不正確")
			}
			p.port = rest[1:]
		}
	} else if i := strings.LastIndexByte(hostport, ':'); i >= 0 {
		host, p.port = hostport[:i], hostport[i+1:]
	}
	host = strings.TrimSuffix(strings.ToLower(host), ".")
	if host == "" {
		return p, errors.New("缺少網域")
	}
	if strings.ContainsAny(host, " @\\") {
		return p, errors.New("網域含有不允許的字元")
	}
	if p.port == "*" {
		p.port = ""
	} else if p.port != "" && strings.Trim(p.port, "0123456789") != "" {
		return p, errors.New("埠號只能是數字或 *")
	}
	p.host = globRegexp(host, '.')

	if path != "" {
		decoded, err := url.PathUnescape(path)
		if err != nil {
			return p, errors.New("路徑編碼不正確")
		}
		p.path = globRegexp(decoded, '/')
	}

	if hasQuery {
		for _, part := range strings.Split(query, "&") {
			if part == "" {
				continue
			}
			k, v, hasValue := strings.Cut(part, "=")
			key, err := url.QueryUnescape(k)
			if err != nil || key == "" {
				return p, fmt.Errorf("參數「%s」格式不正確", part)
			}
			c := queryCond{key: globRegexp(key, 0)}
			if hasValue {
				value, err := url.QueryUnescape(v)
				if err != nil {
					return p, fmt.Errorf("參數「%s」編碼不正確", part)
				}
				c.value = globRegexp(value, 0)
			}
			p.query = append(p.query, c)
		}
	}
	return p, nil
}

// globRegexp 把 * 與 ** 轉成完整比對的正規表示式；sep 是 * 不能跨越的分隔字元，0 代表沒有。
func globRegexp(pat string, sep byte) *regexp.Regexp {
	prefix, suffix := "", ""
	if sep == '.' && strings.HasPrefix(pat, "**.") {
		prefix, pat = `(?:.*\.)?`, pat[3:]
	}
	if sep == '/' && strings.HasSuffix(pat, "/**") {
		pat, suffix = strings.TrimSuffix(pat, "/**"), `(?:/.*)?`
	}
	one := ".*"
	if sep != 0 {
		one = "[^" + regexp.QuoteMeta(string(sep)) + "]*"
	}
	var b strings.Builder
	b.WriteString("^" + prefix)
	for pat != "" {
		switch {
		case strings.HasPrefix(pat, "**"):
			b.WriteString(".*")
			pat = pat[2:]
		case pat[0] == '*':
			b.WriteString(one)
			pat = pat[1:]
		default:
			n := strings.IndexByte(pat, '*')
			if n < 0 {
				n = len(pat)
			}
			b.WriteString(regexp.QuoteMeta(pat[:n]))
			pat = pat[n:]
		}
	}
	b.WriteString(suffix + "$")
	return regexp.MustCompile(b.String())
}

func (p urlPattern) match(u *url.URL) bool {
	scheme := strings.ToLower(u.Scheme)
	if p.scheme != "" && p.scheme != scheme {
		return false
	}
	if !p.host.MatchString(strings.TrimSuffix(strings.ToLower(u.Hostname()), ".")) {
		return false
	}
	if p.port != "" && p.port != effectivePort(u) {
		return false
	}
	if p.path != nil {
		path := u.Path
		if path == "" {
			path = "/"
		}
		if !p.path.MatchString(path) {
			return false
		}
	}
	if len(p.query) > 0 {
		values := u.Query()
		for _, c := range p.query {
			if !c.matchAny(values) {
				return false
			}
		}
	}
	return true
}

func (c queryCond) matchAny(values url.Values) bool {
	for k, vs := range values {
		if !c.key.MatchString(k) {
			continue
		}
		if c.value == nil {
			return true
		}
		for _, v := range vs {
			if c.value.MatchString(v) {
				return true
			}
		}
	}
	return false
}

func effectivePort(u *url.URL) string {
	if p := u.Port(); p != "" {
		return p
	}
	if strings.EqualFold(u.Scheme, "https") {
		return "443"
	}
	return "80"
}

// isRuleLine 判斷名單的一行是不是規則：空行與 # 開頭的註解不算。
func isRuleLine(line string) bool {
	line = strings.TrimSpace(line)
	return line != "" && !strings.HasPrefix(line, "#")
}

// normalizeURLList 去掉空行與前後空白並檢查每條規則；註解行保留，方便使用者在設定頁寫說明。
func normalizeURLList(list []string) ([]string, error) {
	out := []string{}
	for i, line := range list {
		line = strings.TrimSpace(line)
		if line == "" {
			continue
		}
		if isRuleLine(line) {
			if _, err := parseURLPattern(line); err != nil {
				return nil, fmt.Errorf("第 %d 行「%s」：%w", i+1, line, err)
			}
		}
		out = append(out, line)
	}
	return out, nil
}

// firstMatch 回傳名單中第一條符合的規則，沒有符合時回傳空字串。
func firstMatch(list []string, u *url.URL) string {
	for _, line := range list {
		if !isRuleLine(line) {
			continue
		}
		if p, err := parseURLPattern(line); err == nil && p.match(u) {
			return strings.TrimSpace(line)
		}
	}
	return ""
}

// 網址被名單擋下的原因，也是封鎖頁 reason 參數的值。
const (
	reasonBlocklist         = "blocklist"          // 命中黑名單
	reasonAllowlist         = "allowlist"          // 不在白名單，且設定為直接封鎖
	reasonAllowlistExternal = "allowlist-external" // 不在白名單，可交給預設瀏覽器
)

// listBlockReason 依白名單與黑名單判斷 http/https 網址，可以載入時回傳空字串；黑名單優先於白名單。
// rule 是命中的黑名單規則（不在白名單時為空字串）。
func listBlockReason(target string, cfg Config) (reason, rule string) {
	u, err := url.Parse(target)
	if err != nil {
		return "", ""
	}
	if s := strings.ToLower(u.Scheme); s != "http" && s != "https" {
		return "", ""
	}
	if r := firstMatch(cfg.Blocklist, u); r != "" {
		return reasonBlocklist, r
	}
	hasRules := false
	for _, line := range cfg.Allowlist {
		hasRules = hasRules || isRuleLine(line)
	}
	if hasRules && firstMatch(cfg.Allowlist, u) == "" {
		if cfg.AllowlistMode == AllowlistBlock {
			return reasonAllowlist, ""
		}
		return reasonAllowlistExternal, ""
	}
	return "", ""
}
