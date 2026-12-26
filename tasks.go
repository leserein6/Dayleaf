package main

import (
	"context"
	"errors"
	"strings"
	"time"
)

type Task struct {
	ID, Version       int64
	Title, Date, Time string
	Category, Status  int
}

func (t Task) Valid() bool {
	d, de := time.Parse("2006-01-02", t.Date)
	_, te := time.Parse("15:04", t.Time)
	return de == nil && d.Year() >= 1000 && (t.Time == "" || (te == nil && len(t.Time) == 5)) && strings.TrimSpace(t.Title) != "" && len([]rune(t.Title)) <= 150 && t.Category >= 0 && t.Category < 4 && t.Status >= 0 && t.Status < 3
}

var ErrInvalid = errors.New("invalid task")
var ErrConflict = errors.New("record changed or unavailable")

type TaskRepository interface {
	List(context.Context, int64) ([]Task, error)
	Save(context.Context, int64, Task) error
	Delete(context.Context, int64, int64, int64) error
	Import(context.Context, int64, []Task) error
}
type TaskService struct{ Repo TaskRepository }

func (s TaskService) Save(ctx context.Context, user int64, t Task) error {
	t.Title = strings.TrimSpace(t.Title)
	if !t.Valid() || t.ID < 0 || (t.ID == 0 && t.Version != 0) || (t.ID > 0 && t.Version < 1) {
		return ErrInvalid
	}
	return s.Repo.Save(ctx, user, t)
}
func (s TaskService) Import(ctx context.Context, user int64, tasks []Task) error {
	if len(tasks) == 0 || len(tasks) > 10000 {
		return ErrInvalid
	}
	for i, t := range tasks {
		if !t.Valid() {
			return ErrInvalid
		}
		tasks[i].ID = 0
		tasks[i].Version = 0
	}
	return s.Repo.Import(ctx, user, tasks)
}
