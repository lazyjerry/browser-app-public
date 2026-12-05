package main

import (
	"context"
	"crypto/rand"
	"embed"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"io/fs"
	"net"
	"net/http"
	"net/url"
	"sync"
	"time"
)

//go:embed web
var webFS embed.FS

// LocalServer 提供 APP 內建頁面：偏好設定與離線時鐘。只綁 127.0.0.1 的隨機埠。
type LocalServer struct {
	store  *ConfigStore
	token  string
	origin string // 例如 http://127.0.0.1:52341
	host   string

	mu        sync.Mutex
	clearData func() error
}

func startLocalServer(store *ConfigStore) (*LocalServer, error) {
	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return nil, err
	}
	buf := make([]byte, 16)
	if _, err := rand.Read(buf); err != nil {
		return nil, err
	}
	s := &LocalServer{
		store:  store,
		token:  hex.EncodeToString(buf),
		host:   ln.Addr().String(),
		origin: "http://" + ln.Addr().String(),
	}
	sub, _ := fs.Sub(webFS, "web")
	mux := http.NewServeMux()
	mux.Handle("/", http.FileServer(http.FS(sub)))
	mux.HandleFunc("/api/config", s.handleConfig)
	mux.HandleFunc("/api/probe", s.handleProbe)
	mux.HandleFunc("/theme.js", s.handleTheme)
	mux.HandleFunc("/api/clear-data", s.handleClearData)
	srv := &http.Server{Handler: s.guard(mux), ReadHeaderTimeout: 5 * time.Second}
	go srv.Serve(ln)
	return s, nil
}

// guard 擋掉 Host 不是本機位址的請求（DNS rebinding），並禁止把帶 token 的網址當 Referer 送出去。
func (s *LocalServer) guard(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Host != s.host {
			http.Error(w, "forbidden", http.StatusForbidden)
			return
		}
		w.Header().Set("Referrer-Policy", "no-referrer")
		w.Header().Set("Cache-Control", "no-store")
		next.ServeHTTP(w, r)
	})
}

func (s *LocalServer) authorized(r *http.Request) bool {
	return r.URL.Query().Get("token") == s.token
}

func (s *LocalServer) SettingsURL(back string) string {
	q := url.Values{"token": {s.token}, "back": {back}}
	return s.origin + "/settings.html?" + q.Encode()
}

func (s *LocalServer) OfflineURL(target string) string {
	q := url.Values{"token": {s.token}, "target": {target}}
	return s.origin + "/offline.html?" + q.Encode()
}

func (s *LocalServer) BlockedURL(target, reason, rule string) string {
	q := url.Values{"token": {s.token}, "url": {target}, "reason": {reason}, "rule": {rule}}
	return s.origin + "/blocked.html?" + q.Encode()
}

func (s *LocalServer) IsLocal(raw string) bool {
	u, err := url.Parse(raw)
	return err == nil && originOf(u) == s.origin
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	json.NewEncoder(w).Encode(v)
}

func (s *LocalServer) handleConfig(w http.ResponseWriter, r *http.Request) {
	if !s.authorized(r) {
		writeJSON(w, http.StatusForbidden, map[string]string{"error": "forbidden"})
		return
	}
	switch r.Method {
	case http.MethodGet:
		writeJSON(w, http.StatusOK, s.store.Get())
	case http.MethodPost:
		body, err := io.ReadAll(io.LimitReader(r.Body, 64<<10))
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": "格式錯誤"})
			return
		}
		saved, err := s.store.Update(func(c *Config) error { return mergeConfigJSON(c, body) })
		if err != nil {
			writeJSON(w, http.StatusBadRequest, map[string]string{"error": err.Error()})
			return
		}
		writeJSON(w, http.StatusOK, saved)
	default:
		w.WriteHeader(http.StatusMethodNotAllowed)
	}
}

func (s *LocalServer) handleProbe(w http.ResponseWriter, r *http.Request) {
	if !s.authorized(r) {
		writeJSON(w, http.StatusForbidden, map[string]string{"error": "forbidden"})
		return
	}
	target := r.URL.Query().Get("url")
	if _, err := normalizeWebURL(target, true); err != nil {
		writeJSON(w, http.StatusBadRequest, map[string]string{"error": err.Error()})
		return
	}
	err := probe(r.Context(), target)
	resp := map[string]any{"ok": err == nil}
	if err != nil {
		resp["error"] = err.Error()
	}
	writeJSON(w, http.StatusOK, resp)
}

// handleTheme 讓內建頁面在 <head> 同步載入外觀設定，先標好 data-theme 再畫面，切換時不會閃一下。
// 外觀不是機密，不檢查 token。
func (s *LocalServer) handleTheme(w http.ResponseWriter, r *http.Request) {
	theme, _ := json.Marshal(s.store.Get().Theme)
	w.Header().Set("Content-Type", "text/javascript; charset=utf-8")
	fmt.Fprintf(w, "document.documentElement.dataset.theme = %s;\n", theme)
}

var probeClient = &http.Client{Timeout: 4 * time.Second}

// probe 判斷網址能不能用：連不上、逾時、TLS 錯誤或 5xx 都算不能用；4xx 代表伺服器活著，照樣載入讓網頁自己顯示。
func probe(ctx context.Context, target string) error {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, target, nil)
	if err != nil {
		return err
	}
	resp, err := probeClient.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	io.Copy(io.Discard, io.LimitReader(resp.Body, 64<<10))
	if resp.StatusCode >= 500 {
		return fmt.Errorf("HTTP %d", resp.StatusCode)
	}
	return nil
}

// OnClearData 設定清除網站資料的實作；伺服器先啟動、App 後建立，所以另外設定。
func (s *LocalServer) OnClearData(f func() error) {
	s.mu.Lock()
	s.clearData = f
	s.mu.Unlock()
}

// handleClearData 清除網站資料，清完才回應，設定頁才能如實顯示結果。
func (s *LocalServer) handleClearData(w http.ResponseWriter, r *http.Request) {
	if !s.authorized(r) {
		writeJSON(w, http.StatusForbidden, map[string]string{"error": "forbidden"})
		return
	}
	if r.Method != http.MethodPost {
		w.WriteHeader(http.StatusMethodNotAllowed)
		return
	}
	s.mu.Lock()
	f := s.clearData
	s.mu.Unlock()
	if f == nil {
		writeJSON(w, http.StatusServiceUnavailable, map[string]string{"error": "尚未就緒"})
		return
	}
	if err := f(); err != nil {
		writeJSON(w, http.StatusInternalServerError, map[string]string{"error": err.Error()})
		return
	}
	writeJSON(w, http.StatusOK, map[string]bool{"ok": true})
}
