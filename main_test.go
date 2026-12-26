package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strconv"
	"strings"
	"testing"
	"time"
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
func TestDomain(t *testing.T) {
	for _, d := range []string{"2026-02-29", "2026-04-31", "1999/1/2"} {
		if (Task{Date: d, Title: "x"}).Valid() {
			t.Fatal(d)
		}
	}
	if !(Task{Title: "全天", Date: "2028-02-29"}).Valid() {
		t.Fatal("leap day")
	}
}
func TestAccounts(t *testing.T) {
	if os.Getenv("DAYLEAF_TEST") != "1" {
		t.Skip("set DAYLEAF_TEST=1 on a test database")
	}
	db, e := connect(os.Getenv("DB_ADDR"), os.Getenv("DB_PASSWORD"))
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	const origin = "http://127.0.0.1:17363"
	h := routes(Auth{db, []byte(strings.Repeat("k", 32)), "testing", false}, TaskService{MySQL{db}}, nil, origin)
	type client struct {
		cookie *http.Cookie
		Account
	}
	call := func(c *client, method, route, body string, status int) string {
		r := httptest.NewRequest(method, origin+"/api/"+route, strings.NewReader(body))
		r.Header.Set("X-Dayleaf", "1")
		r.Header.Set("Origin", origin)
		if c.cookie != nil {
			r.AddCookie(c.cookie)
			r.Header.Set("X-Account", strconv.FormatInt(c.ID, 10))
		}
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s: got %d want %d", route, w.Code, status)
		}
		if (route == "register" || route == "login") && status == 200 {
			c.cookie = w.Result().Cookies()[0]
			if !c.cookie.HttpOnly {
				t.Fatal("cookie")
			}
			json.Unmarshal(w.Body.Bytes(), &c.Account)
		}
		return w.Body.String()
	}
	var a, b, phone client
	call(&a, "GET", "tasks", "", 401)
	register := func(c *client, tag string) string {
		name := fmt.Sprintf("test%s%d", tag, time.Now().UnixNano())
		body := fmt.Sprintf(`{"Username":"%s","Password":"only-in-test","Invite":"testing"}`, name)
		call(c, "POST", "register", body, 200)
		return body
	}
	body := register(&a, "a")
	defer db.Exec("DELETE FROM users WHERE id=?", a.ID)
	register(&b, "b")
	defer db.Exec("DELETE FROM users WHERE id=?", b.ID)
	call(&phone, "POST", "login", strings.Replace(body, "only-in-test", "wrong-credentials", 1), 401)
	call(&phone, "POST", "login", body, 200)
	if phone.ID != a.ID || a.ID == b.ID {
		t.Fatal("identity")
	}
	const task = `{"Title":"私有任务","Date":"2026-12-26","Time":"19:00"}`
	call(&a, "POST", "tasks", task, 204)
	var data struct{ Tasks []Task }
	json.Unmarshal([]byte(call(&phone, "GET", "tasks", "", 200)), &data)
	if len(data.Tasks) != 1 || data.Tasks[0].Date != "2026-12-26" {
		t.Fatal("sync")
	}
	if strings.Contains(call(&b, "GET", "tasks", "", 200), "私有任务") {
		t.Fatal("cross user")
	}
	v := data.Tasks[0]
	v.Status = 2
	edit, _ := json.Marshal(v)
	path := fmt.Sprintf("tasks/%d?version=", v.ID)
	call(&b, "POST", "tasks", string(edit), 409)
	call(&b, "DELETE", path+"1", "", 409)
	call(&a, "POST", "tasks", string(edit), 204)
	call(&phone, "POST", "tasks", string(edit), 409)
	call(&a, "DELETE", path+"1", "", 409)
	call(&phone, "DELETE", path+"2", "", 204)
	call(&a, "POST", "import", "["+task+",{}]", 400)
	call(&a, "POST", "import", "["+task+"]", 204)
	call(&a, "POST", "import", "["+task+"]", 409)
	call(&a, "POST", "logout", "{}", 204)
	call(&a, "GET", "tasks", "", 401)
	call(&phone, "GET", "tasks", "", 200)
}
