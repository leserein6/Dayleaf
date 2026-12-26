package main

import (
	"embed"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"net/url"
	"os"
	"strconv"
	"strings"
	"sync"
	"time"
)

//go:embed build/app.js build/app.css
var assets embed.FS

func response(w http.ResponseWriter, e error) {
	switch {
	case e == nil:
		w.WriteHeader(204)
	case errors.Is(e, ErrInvalid):
		w.WriteHeader(400)
	case errors.Is(e, ErrConflict):
		w.WriteHeader(409)
	default:
		w.WriteHeader(500)
	}
}
func routes(a Auth, s TaskService, p Planner, origin string) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /{$}", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		fmt.Fprint(w, `<!doctype html><html lang="zh-CN"><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Dayleaf 日序</title><link rel="stylesheet" href="/build/app.css"><div id="app"></div><script src="/build/app.js"></script></html>`)
	})
	mux.Handle("GET /build/", http.FileServer(http.FS(assets)))
	// Limit expensive authentication and model calls across this personal instance.
	var mu sync.Mutex
	last := time.Now()
	authQuota, aiQuota := 20, 10
	allow := func(q *int) bool {
		mu.Lock()
		defer mu.Unlock()
		if time.Since(last) >= time.Minute {
			last = time.Now()
			authQuota, aiQuota = 20, 10
		}
		if *q == 0 {
			return false
		}
		*q--
		return true
	}
	for _, op := range []string{"register", "login"} {
		mux.HandleFunc("POST /api/"+op, func(w http.ResponseWriter, r *http.Request) {
			if !allow(&authQuota) {
				w.WriteHeader(429)
				return
			}
			a.login(w, r, op == "register")
		})
	}
	private := func(pattern string, f func(http.ResponseWriter, *http.Request, Account)) {
		mux.HandleFunc(pattern, func(w http.ResponseWriter, r *http.Request) {
			u, e := a.session(r.Context(), r)
			if e != nil {
				w.WriteHeader(401)
				return
			}
			if r.URL.Path != "/api/me" && r.Header.Get("X-Account") != strconv.FormatInt(u.ID, 10) {
				w.WriteHeader(401)
				return
			}
			f(w, r, u)
		})
	}
	private("GET /api/me", func(w http.ResponseWriter, r *http.Request, u Account) { json.NewEncoder(w).Encode(u) })
	private("POST /api/logout", func(w http.ResponseWriter, r *http.Request, u Account) {
		_, e := a.DB.ExecContext(r.Context(), "DELETE FROM sessions WHERE id=?", u.Session)
		a.cookie(w, "", -1)
		response(w, e)
	})
	private("GET /api/tasks", func(w http.ResponseWriter, r *http.Request, u Account) {
		ts, e := s.Repo.List(r.Context(), u.ID)
		if e != nil {
			response(w, e)
			return
		}
		json.NewEncoder(w).Encode(map[string]any{"tasks": ts, "ai": p != nil})
	})
	private("POST /api/tasks", func(w http.ResponseWriter, r *http.Request, u Account) {
		var t Task
		if json.NewDecoder(r.Body).Decode(&t) != nil {
			w.WriteHeader(400)
			return
		}
		response(w, s.Save(r.Context(), u.ID, t))
	})
	private("DELETE /api/tasks/{id}", func(w http.ResponseWriter, r *http.Request, u Account) {
		id, _ := strconv.ParseInt(r.PathValue("id"), 10, 64)
		v, _ := strconv.ParseInt(r.URL.Query().Get("version"), 10, 64)
		response(w, s.Repo.Delete(r.Context(), u.ID, id, v))
	})
	private("POST /api/import", func(w http.ResponseWriter, r *http.Request, u Account) {
		var tasks []Task
		if json.NewDecoder(r.Body).Decode(&tasks) != nil {
			w.WriteHeader(400)
			return
		}
		response(w, s.Import(r.Context(), u.ID, tasks))
	})
	private("POST /api/parse", func(w http.ResponseWriter, r *http.Request, u Account) {
		if p == nil {
			w.WriteHeader(503)
			return
		}
		var text string
		if json.NewDecoder(r.Body).Decode(&text) != nil || strings.TrimSpace(text) == "" || len([]rune(text)) > 500 {
			w.WriteHeader(400)
			return
		}
		if !allow(&aiQuota) {
			w.WriteHeader(429)
			return
		}
		t, e := p.Parse(r.Context(), text)
		if e != nil {
			w.WriteHeader(502)
			return
		}
		json.NewEncoder(w).Encode(t)
	})
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != "GET" && (r.Header.Get("Origin") != origin || r.Header.Get("X-Dayleaf") != "1") {
			w.WriteHeader(403)
			return
		}
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("Content-Security-Policy", "default-src 'self'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'; base-uri 'none'")
		w.Header().Set("X-Content-Type-Options", "nosniff")
		if strings.HasPrefix(r.URL.Path, "/api/") {
			w.Header().Set("Content-Type", "application/json")
		}
		limit := int64(8192)
		if r.URL.Path == "/api/import" {
			limit = 8 << 20
		}
		r.Body = http.MaxBytesReader(w, r.Body, limit)
		mux.ServeHTTP(w, r)
	})
}
func env(k, def string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return def
}
func main() {
	origin := env("PUBLIC_ORIGIN", "http://127.0.0.1:17363")
	u, e := url.Parse(origin)
	if e != nil || u.Host == "" || u.Path != "" || u.RawQuery != "" || u.Fragment != "" || (u.Scheme != "https" && origin != "http://127.0.0.1:17363") {
		log.Fatal("PUBLIC_ORIGIN must be HTTPS or the default local address")
	}
	key, invite, password := os.Getenv("JWT_SECRET"), os.Getenv("INVITE_CODE"), os.Getenv("DB_PASSWORD")
	if len(key) < 32 || len(invite) < 6 || password == "" {
		log.Fatal("configure JWT_SECRET, INVITE_CODE and DB_PASSWORD")
	}
	db, e := connect(env("DB_ADDR", "127.0.0.1:3306"), password)
	if e != nil {
		log.Fatal(e)
	}
	defer db.Close()
	var p Planner
	if k := os.Getenv("DEEPSEEK_API_KEY"); k != "" {
		p = DeepSeek{k, env("DEEPSEEK_MODEL", "deepseek-v4-flash"), &http.Client{Timeout: 35 * time.Second}}
	}
	handler := routes(Auth{db, []byte(key), invite, u.Scheme == "https"}, TaskService{MySQL{db}}, p, origin)
	server := &http.Server{Addr: env("LISTEN_ADDR", ":8080"), Handler: handler, ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 20 * time.Second, WriteTimeout: 55 * time.Second}
	log.Println("Dayleaf", origin)
	log.Fatal(server.ListenAndServe())
}
