package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"time"
)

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
	if resp.StatusCode != 200 || json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(&result) != nil || len(result.Choices) == 0 || json.Unmarshal([]byte(result.Choices[0].Message.Content), &t) != nil || !t.Valid() {
		return Task{}, errors.New("invalid response")
	}
	t.ID = 0
	t.Version = 0
	t.Status = 0
	return t, nil
}
