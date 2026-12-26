package main

import (
	"context"
	"crypto/rand"
	"crypto/subtle"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"
	"github.com/go-sql-driver/mysql"
	"github.com/golang-jwt/jwt/v5"
	"golang.org/x/crypto/bcrypt"
	"net/http"
	"regexp"
	"strconv"
	"strings"
	"time"
)

type Auth struct {
	DB     *sql.DB
	Key    []byte
	Invite string
	Secure bool
}
type Account struct {
	ID      int64
	Name    string
	Session string `json:"-"`
}
type credentials struct{ Username, Password, Invite string }

var usernamePattern = regexp.MustCompile("^[a-z0-9_]{3,32}$")

const lifetime = 7 * 24 * time.Hour

func (a Auth) cookie(w http.ResponseWriter, token string, max int) {
	http.SetCookie(w, &http.Cookie{Name: "dayleaf_session", Value: token, Path: "/api/", MaxAge: max, HttpOnly: true, Secure: a.Secure, SameSite: http.SameSiteStrictMode})
}
func (a Auth) session(ctx context.Context, r *http.Request) (Account, error) {
	var user Account
	cookie, e := r.Cookie("dayleaf_session")
	if e != nil {
		return user, e
	}
	claims := new(jwt.RegisteredClaims)
	token, e := jwt.ParseWithClaims(cookie.Value, claims, func(t *jwt.Token) (any, error) { return a.Key, nil }, jwt.WithValidMethods([]string{"HS256"}), jwt.WithIssuer("dayleaf"), jwt.WithExpirationRequired())
	if e != nil || !token.Valid {
		return user, http.ErrNoCookie
	}
	user.Session = claims.ID
	e = a.DB.QueryRowContext(ctx, "SELECT u.id,u.username FROM users u JOIN sessions s ON s.user_id=u.id WHERE s.id=? AND u.id=? AND s.expires>?", claims.ID, claims.Subject, time.Now().Unix()).Scan(&user.ID, &user.Name)
	return user, e
}
func (a Auth) login(w http.ResponseWriter, r *http.Request, register bool) {
	var c credentials
	if json.NewDecoder(r.Body).Decode(&c) != nil {
		w.WriteHeader(400)
		return
	}
	name := strings.ToLower(strings.TrimSpace(c.Username))
	if !usernamePattern.MatchString(name) || len(c.Password) < 10 || len(c.Password) > 72 {
		w.WriteHeader(400)
		return
	}
	ctx := r.Context()
	var id int64
	if register {
		if subtle.ConstantTimeCompare([]byte(c.Invite), []byte(a.Invite)) != 1 {
			w.WriteHeader(403)
			return
		}
		hash, e := bcrypt.GenerateFromPassword([]byte(c.Password), 12)
		if e != nil {
			w.WriteHeader(500)
			return
		}
		result, e := a.DB.ExecContext(ctx, "INSERT INTO users(username,password_hash) VALUES(?,?)", name, hash)
		if e != nil {
			var m *mysql.MySQLError
			if errors.As(e, &m) && m.Number == 1062 {
				w.WriteHeader(409)
			} else {
				w.WriteHeader(500)
			}
			return
		}
		id, _ = result.LastInsertId()
	} else {
		var hash []byte
		e := a.DB.QueryRowContext(ctx, "SELECT id,password_hash FROM users WHERE username=?", name).Scan(&id, &hash)
		if e != nil && !errors.Is(e, sql.ErrNoRows) {
			w.WriteHeader(500)
			return
		}
		if e != nil || bcrypt.CompareHashAndPassword(hash, []byte(c.Password)) != nil {
			w.WriteHeader(401)
			return
		}
	}
	now := time.Now()
	expires := now.Add(lifetime)
	buf := make([]byte, 24)
	rand.Read(buf)
	sid := hex.EncodeToString(buf)
	claims := jwt.RegisteredClaims{Issuer: "dayleaf", Subject: strconv.FormatInt(id, 10), ID: sid, IssuedAt: jwt.NewNumericDate(now), ExpiresAt: jwt.NewNumericDate(expires)}
	token, e := jwt.NewWithClaims(jwt.SigningMethodHS256, claims).SignedString(a.Key)
	if e != nil {
		w.WriteHeader(500)
		return
	}
	a.DB.ExecContext(ctx, "DELETE FROM sessions WHERE expires<=?", now.Unix())
	if _, e = a.DB.ExecContext(ctx, "INSERT INTO sessions(id,user_id,expires) VALUES(?,?,?)", sid, id, expires.Unix()); e != nil {
		w.WriteHeader(500)
		return
	}
	a.cookie(w, token, int(lifetime.Seconds()))
	json.NewEncoder(w).Encode(Account{ID: id, Name: name})
}
