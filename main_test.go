package main

import (
	"context"
	"io"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"
)

type transport func(*http.Request) (*http.Response, error)

func (f transport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }
func TestDeepSeek(t *testing.T) {
	p := DeepSeek{"dummy", "test", &http.Client{Transport: transport(func(r *http.Request) (*http.Response, error) {
		if r.Header.Get("Authorization") != "Bearer dummy" || r.URL.Host != "api.deepseek.com" {
			t.Fatal("bad request")
		}
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(`{"choices":[{"message":{"content":"{\"Title\":\"复习\",\"Date\":\"2027-02-10\",\"ID\":99}"}}]}`))}, nil
	})}}
	v, e := p.Parse(context.Background(), "复习")
	if e != nil || v.ID != 0 || v.Title != "复习" {
		t.Fatal(v, e)
	}
}
func TestStorage(t *testing.T) {
	path := filepath.Join(t.TempDir(), "test.sqlite")
	run := func(method, url, body string, status int) string {
		db, e := store(path)
		if e != nil {
			t.Fatal(e)
		}
		defer db.Close()
		r := httptest.NewRequest(method, "http://"+addr+url, strings.NewReader(body))
		r.Header.Set("Origin", "http://"+addr)
		if status != 403 {
			r.Header.Set("X-Dayleaf", "1")
		}
		w := httptest.NewRecorder()
		routes(db, nil, func() {}).ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %d", url, w.Code)
		}
		return w.Body.String()
	}
	const u = "/api/tasks"
	run("POST", u, "{}", 403)
	run("POST", u, `{"Title":"复习","Date":"2027-02-29"}`, 400)
	run("POST", u, `{"Title":"复习","Date":"2027-02-28"}`, 204)
	if !strings.Contains(run("GET", u, "", 200), "复习") {
		t.Fatal("persistence")
	}
	run("POST", u, `{"ID":1,"Title":"Read","Date":"2027-03-01","Status":2}`, 204)
	if !strings.Contains(run("GET", u, "", 200), `"Status":2`) {
		t.Fatal("update")
	}
	run("DELETE", u+"/1", "", 204)
	if !strings.Contains(run("GET", u, "", 200), `"tasks":[]`) {
		t.Fatal("delete")
	}
	run("POST", "/api/parse", "", 503)
}
