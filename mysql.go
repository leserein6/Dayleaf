package main

import (
	"context"
	"database/sql"
	"github.com/go-sql-driver/mysql"
	"time"
)

type MySQL struct{ DB *sql.DB }

func connect(addr, password string) (*sql.DB, error) {
	cfg := mysql.NewConfig()
	cfg.Net = "tcp"
	cfg.Addr = addr
	cfg.User = "dayleaf"
	cfg.Passwd = password
	cfg.DBName = "dayleaf"
	cfg.Timeout = 5 * time.Second
	cfg.ReadTimeout = 12 * time.Second
	cfg.WriteTimeout = 12 * time.Second
	conn, e := mysql.NewConnector(cfg)
	if e != nil {
		return nil, e
	}
	db := sql.OpenDB(conn)
	db.SetMaxOpenConns(15)
	db.SetMaxIdleConns(5)
	db.SetConnMaxLifetime(3 * time.Minute)
	for _, stmt := range []string{
		"CREATE TABLE IF NOT EXISTS users(id BIGINT PRIMARY KEY AUTO_INCREMENT, username VARCHAR(32) UNIQUE NOT NULL, password_hash VARBINARY(128) NOT NULL, imported BOOLEAN NOT NULL DEFAULT FALSE) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
		"CREATE TABLE IF NOT EXISTS sessions(id CHAR(48) PRIMARY KEY,user_id BIGINT NOT NULL,expires BIGINT NOT NULL,FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE,INDEX(expires)) ENGINE=InnoDB",
		"CREATE TABLE IF NOT EXISTS tasks(id BIGINT PRIMARY KEY AUTO_INCREMENT,user_id BIGINT NOT NULL,title VARCHAR(150) NOT NULL,task_date DATE NOT NULL,task_time CHAR(5) NOT NULL,category TINYINT NOT NULL,status TINYINT NOT NULL,version BIGINT NOT NULL DEFAULT 1,FOREIGN KEY(user_id) REFERENCES users(id) ON DELETE CASCADE, INDEX calendar(user_id,task_date,task_time)) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4",
	} {
		if _, e = db.Exec(stmt); e != nil {
			db.Close()
			return nil, e
		}
	}
	return db, nil
}
func (m MySQL) List(ctx context.Context, uid int64) ([]Task, error) {
	rows, e := m.DB.QueryContext(ctx, "SELECT id,version,title,task_date,task_time,category,status FROM tasks WHERE user_id=? ORDER BY task_date,task_time='',task_time,id", uid)
	if e != nil {
		return nil, e
	}
	defer rows.Close()
	tasks := []Task{}
	for rows.Next() {
		var t Task
		if e = rows.Scan(&t.ID, &t.Version, &t.Title, &t.Date, &t.Time, &t.Category, &t.Status); e != nil {
			return nil, e
		}
		tasks = append(tasks, t)
	}
	return tasks, rows.Err()
}

const insertTask = "INSERT INTO tasks(user_id,title,task_date,task_time,category,status) VALUES(?,?,?,?,?,?)"

func changed(r sql.Result, e error) error {
	if e != nil {
		return e
	}
	n, e := r.RowsAffected()
	if e != nil {
		return e
	}
	if n != 1 {
		return ErrConflict
	}
	return nil
}
func (m MySQL) Save(ctx context.Context, uid int64, t Task) error {
	if t.ID == 0 {
		return changed(m.DB.ExecContext(ctx, insertTask, uid, t.Title, t.Date, t.Time, t.Category, t.Status))
	}
	return changed(m.DB.ExecContext(ctx, "UPDATE tasks SET title=?,task_date=?,task_time=?,category=?,status=?,version=version+1 WHERE user_id=? AND id=? AND version=?", t.Title, t.Date, t.Time, t.Category, t.Status, uid, t.ID, t.Version))
}
func (m MySQL) Delete(ctx context.Context, uid, id, version int64) error {
	return changed(m.DB.ExecContext(ctx, "DELETE FROM tasks WHERE user_id=? AND id=? AND version=?", uid, id, version))
}
func (m MySQL) Import(ctx context.Context, uid int64, ts []Task) error {
	tx, e := m.DB.BeginTx(ctx, nil)
	if e != nil {
		return e
	}
	defer tx.Rollback()
	if e = changed(tx.ExecContext(ctx, "UPDATE users SET imported=TRUE WHERE id=? AND imported=FALSE", uid)); e != nil {
		return e
	}
	for _, t := range ts {
		if _, e = tx.ExecContext(ctx, insertTask, uid, t.Title, t.Date, t.Time, t.Category, t.Status); e != nil {
			return e
		}
	}
	return tx.Commit()
}
