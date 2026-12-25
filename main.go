package main

import (
	"bytes"
	"context"
	"database/sql"
	"embed"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"net"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"time"

	_ "github.com/ncruces/go-sqlite3/driver"
	_ "github.com/ncruces/go-sqlite3/embed"
)

//go:embed build/app.js build/app.css
var assets embed.FS

const addr = "127.0.0.1:17362"

type Task struct {
	ID                int64
	Title, Date, Time string
	Category, Status  int
}

func (t Task) valid() bool {
	_, de := time.Parse("2006-01-02", t.Date)
	_, te := time.Parse("15:04", t.Time)
	return de == nil && (t.Time == "" || te == nil) && strings.TrimSpace(t.Title) != "" && len([]rune(t.Title)) <= 150 && t.Category >= 0 && t.Category < 4 && t.Status >= 0 && t.Status < 3
}
func store(path string) (*sql.DB, error) {
	db, err := sql.Open("sqlite3", path)
	if err != nil {
		return nil, err
	}
	db.SetMaxOpenConns(1)
	_, err = db.Exec("CREATE TABLE IF NOT EXISTS tasks(id INTEGER PRIMARY KEY AUTOINCREMENT,title TEXT NOT NULL,date TEXT,time TEXT,category INTEGER,status INTEGER)")
	if err != nil {
		db.Close()
		return nil, err
	}
	return db, nil
}

type Planner interface {
	Parse(context.Context, string) (Task, error)
}
type DeepSeek struct {
	Key, Model string
	Client     *http.Client
}

func (p DeepSeek) Parse(ctx context.Context, text string) (Task, error) {
	var t Task
	prompt := "今天是" + time.Now().Format("2006-01-02 Monday") + "。只解析一个待办，返回 JSON 对象字段 Title(任务名),Date(YYYY-MM-DD),Time(HH:MM),Category(数字，工作0 学习1 生活2 运动3)。未写日期用今天，未写时间用空字符串。"
	body, _ := json.Marshal(map[string]any{"model": p.Model, "thinking": map[string]string{"type": "disabled"}, "response_format": map[string]string{"type": "json_object"}, "messages": []map[string]string{{"role": "system", "content": prompt}, {"role": "user", "content": text}}})
	req, err := http.NewRequestWithContext(ctx, "POST", "https://api.deepseek.com/chat/completions", bytes.NewReader(body))
	if err != nil {
		return t, err
	}
	req.Header.Set("Authorization", "Bearer "+p.Key)
	req.Header.Set("Content-Type", "application/json")
	resp, err := p.Client.Do(req)
	if err != nil {
		return t, err
	}
	defer resp.Body.Close()
	var result struct {
		Choices []struct{ Message struct{ Content string } }
	}
	if resp.StatusCode != 200 || json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(&result) != nil || len(result.Choices) == 0 || json.Unmarshal([]byte(result.Choices[0].Message.Content), &t) != nil || !t.valid() {
		return Task{}, errors.New("invalid response")
	}
	t.ID = 0
	t.Status = 0
	return t, nil
}
func routes(db *sql.DB, p Planner, quit func()) http.Handler {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /{$}", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		fmt.Fprint(w, `<!doctype html><html lang="zh-CN"><meta charset="UTF-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Dayleaf 日序</title><link rel="stylesheet" href="/build/app.css"><div id="app"></div><script src="/build/app.js"></script></html>`)
	})
	mux.Handle("GET /build/", http.FileServer(http.FS(assets)))
	mux.HandleFunc("GET /api/tasks", func(w http.ResponseWriter, r *http.Request) {
		rows, err := db.Query("SELECT id,title,date,time,category,status FROM tasks ORDER BY date,time='',time,id")
		if err != nil {
			w.WriteHeader(500)
			return
		}
		defer rows.Close()
		ts := []Task{}
		for rows.Next() {
			var t Task
			if rows.Scan(&t.ID, &t.Title, &t.Date, &t.Time, &t.Category, &t.Status) != nil {
				w.WriteHeader(500)
				return
			}
			ts = append(ts, t)
		}
		if rows.Err() != nil {
			w.WriteHeader(500)
			return
		}
		json.NewEncoder(w).Encode(map[string]any{"tasks": ts, "ai": p != nil})
	})
	mux.HandleFunc("POST /api/tasks", func(w http.ResponseWriter, r *http.Request) {
		var t Task
		if json.NewDecoder(r.Body).Decode(&t) != nil || !t.valid() {
			w.WriteHeader(400)
			return
		}
		args := []any{strings.TrimSpace(t.Title), t.Date, t.Time, t.Category, t.Status}
		query := "INSERT INTO tasks(title,date,time,category,status) VALUES(?,?,?,?,?)"
		if t.ID != 0 {
			query = "UPDATE tasks SET title=?,date=?,time=?,category=?,status=? WHERE id=?"
			args = append(args, t.ID)
		}
		res, e := db.Exec(query, args...)
		if e != nil {
			w.WriteHeader(500)
			return
		}
		if n, _ := res.RowsAffected(); n == 0 {
			w.WriteHeader(404)
			return
		}
		w.WriteHeader(204)
	})
	mux.HandleFunc("DELETE /api/tasks/{id}", func(w http.ResponseWriter, r *http.Request) {
		if _, e := db.Exec("DELETE FROM tasks WHERE id=?", r.PathValue("id")); e != nil {
			w.WriteHeader(500)
			return
		}
		w.WriteHeader(204)
	})
	mux.HandleFunc("POST /api/parse", func(w http.ResponseWriter, r *http.Request) {
		if p == nil {
			w.WriteHeader(503)
			return
		}
		var text string
		if json.NewDecoder(r.Body).Decode(&text) != nil || strings.TrimSpace(text) == "" || len([]rune(text)) > 500 {
			w.WriteHeader(400)
			return
		}
		t, e := p.Parse(r.Context(), text)
		if e != nil {
			w.WriteHeader(502)
			return
		}
		json.NewEncoder(w).Encode(t)
	})
	mux.HandleFunc("POST /api/quit", func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(204); go quit() })
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Host != addr || (r.Method != "GET" && (r.Header.Get("Origin") != "http://"+addr || r.Header.Get("X-Dayleaf") != "1")) {
			w.WriteHeader(403)
			return
		}
		w.Header().Set("Cache-Control", "no-store")
		w.Header().Set("Content-Security-Policy", "default-src 'self'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'")
		w.Header().Set("X-Dayleaf", "1")
		r.Body = http.MaxBytesReader(w, r.Body, 8192)
		mux.ServeHTTP(w, r)
	})
}
func open() {
	if runtime.GOOS == "darwin" {
		exec.Command("/usr/bin/open", "http://"+addr).Run()
	}
}
func main() {
	dir, e := os.UserConfigDir()
	if e != nil {
		log.Fatal(e)
	}
	dir = filepath.Join(dir, "Dayleaf")
	if e = os.MkdirAll(dir, 0700); e != nil {
		log.Fatal(e)
	}
	l, e := net.Listen("tcp", addr)
	if e != nil {
		client := http.Client{Timeout: time.Second}
		resp, err := client.Get("http://" + addr)
		if err == nil && resp.Header.Get("X-Dayleaf") == "1" {
			resp.Body.Close()
			open()
			return
		}
		log.Fatal(e)
	}
	db, e := store(filepath.Join(dir, "tasks.sqlite"))
	if e != nil {
		log.Fatal(e)
	}
	defer db.Close()
	var p Planner
	if key := os.Getenv("DEEPSEEK_API_KEY"); key != "" {
		model := os.Getenv("DEEPSEEK_MODEL")
		if model == "" {
			model = "deepseek-v4-flash"
		}
		p = DeepSeek{key, model, &http.Client{Timeout: 35 * time.Second}}
	}
	s := &http.Server{ReadHeaderTimeout: 5 * time.Second, ReadTimeout: 10 * time.Second}
	stopped := make(chan struct{})
	s.Handler = routes(db, p, func() { s.Shutdown(context.Background()); close(stopped) })
	log.Println("http://" + addr)
	go open()
	if e = s.Serve(l); e != http.ErrServerClosed {
		log.Fatal(e)
	}
	<-stopped
}
