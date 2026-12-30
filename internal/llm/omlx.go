package llm

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"
)

// Client talks to the local oMLX server and, optionally, to a llama.cpp
// server running a cross-encoder for reranking.
type Client struct {
	BaseURL     string // http://127.0.0.1:8000
	ChatModel   string // gemma-4-12B-it-oQ4e-mtp
	RerankerURL string // optional llama.cpp server (--reranking)
	APIKey      func(context.Context) (string, error)
	HTTP        *http.Client
	MemoryWaits []time.Duration
}

// New builds a client.
func New(baseURL, chatModel, rerankerURL string, timeout time.Duration) *Client {
	return &Client{BaseURL: strings.TrimSuffix(baseURL, "/"), ChatModel: chatModel,
		RerankerURL: strings.TrimSuffix(rerankerURL, "/"), HTTP: &http.Client{Timeout: timeout},
		MemoryWaits: []time.Duration{30 * time.Second, time.Minute, 2 * time.Minute}}
}

// Message is a chat message.
type Message struct {
	Role    string `json:"role"`
	Content string `json:"content"`
}

// ChatRequest is one completion.
type ChatRequest struct {
	System      string
	Prompt      string
	Temperature float64
	MaxTokens   int
	// Schema, when set, asks oMLX for structured output (JSON schema).
	Schema json.RawMessage
}

var ErrCutAnswer = errors.New("llm: the answer was cut at the token limit of oMLX")

func (c *Client) omlx(ctx context.Context, method, path string, in, out any) error {
	key := ""
	if c.APIKey != nil {
		var err error
		if key, err = c.APIKey(ctx); err != nil {
			return err
		}
	}
	for attempt := 0; ; attempt++ {
		err := c.send(ctx, method, c.BaseURL+path, key, in, out)
		var refused *APIError
		switch {
		case err == nil:
			return nil
		case !errors.As(err, &refused):
			return fmt.Errorf("%w (is oMLX running?)", err)
		case !strings.HasPrefix(refused.Code, "prefill_memory_") || attempt == len(c.MemoryWaits):
			return err
		}
		select {
		case <-ctx.Done():
			return ctx.Err()
		case <-time.After(c.MemoryWaits[attempt]):
		}
	}
}

func (c *Client) send(ctx context.Context, method, url, key string, in, out any) error {
	var body io.Reader
	if in != nil {
		data, err := json.Marshal(in)
		if err != nil {
			return err
		}
		body = bytes.NewReader(data)
	}
	req, err := http.NewRequestWithContext(ctx, method, url, body)
	if err != nil {
		return err
	}
	req.Header.Set("Content-Type", "application/json")
	if key != "" {
		req.Header.Set("Authorization", "Bearer "+key)
	}
	resp, err := c.HTTP.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	data, err := io.ReadAll(io.LimitReader(resp.Body, 64<<20))
	if err != nil {
		return err
	}
	var failure struct {
		Error struct {
			Message string `json:"message"`
			Code    any    `json:"code"`
		} `json:"error"`
	}
	json.Unmarshal(data, &failure)
	if resp.StatusCode != http.StatusOK || failure.Error.Message != "" {
		code, _ := failure.Error.Code.(string)
		return &APIError{Status: resp.StatusCode, Code: code, Message: orRaw(failure.Error.Message, data)}
	}
	return json.Unmarshal(data, out)
}

func orRaw(msg string, data []byte) string {
	if msg != "" {
		return msg
	}
	return strings.TrimSpace(string(data))
}

// APIError is an answer that reports an error.
type APIError struct {
	Status  int
	Code    string
	Message string
}

func (e *APIError) Error() string { return fmt.Sprintf("llm: HTTP %d: %s", e.Status, e.Message) }

// Chat runs a non-streaming chat completion and returns the answer text.
func (c *Client) Chat(ctx context.Context, r ChatRequest) (string, error) {
	msgs := []Message{}
	if r.System != "" {
		msgs = append(msgs, Message{Role: "system", Content: r.System})
	}
	msgs = append(msgs, Message{Role: "user", Content: r.Prompt})
	in := map[string]any{
		"model":                c.ChatModel,
		"messages":             msgs,
		"stream":               false,
		"temperature":          r.Temperature,
		"chat_template_kwargs": map[string]any{"enable_thinking": false},
	}
	if r.MaxTokens > 0 {
		in["max_tokens"] = r.MaxTokens
	}
	if len(r.Schema) > 0 {
		in["response_format"] = map[string]any{"type": "json_schema",
			"json_schema": map[string]any{"name": "answer", "schema": r.Schema, "strict": true}}
	}
	var out struct {
		Choices []struct {
			Message      Message `json:"message"`
			FinishReason string  `json:"finish_reason"`
		} `json:"choices"`
	}
	if err := c.omlx(ctx, http.MethodPost, "/v1/chat/completions", in, &out); err != nil {
		return "", err
	}
	if len(out.Choices) == 0 {
		return "", errors.New("llm: oMLX answered without a message")
	}
	if out.Choices[0].FinishReason == "length" {
		return "", ErrCutAnswer
	}
	return strings.TrimSpace(out.Choices[0].Message.Content), nil
}

// Rerank scores documents against a query with the llama.cpp cross-encoder.
// It returns ErrNoReranker when no reranker is configured.
func (c *Client) Rerank(ctx context.Context, query string, docs []string) ([]float64, error) {
	if c.RerankerURL == "" {
		return nil, ErrNoReranker
	}
	var out struct {
		Results []struct {
			Index          int     `json:"index"`
			RelevanceScore float64 `json:"relevance_score"`
		} `json:"results"`
	}
	in := map[string]any{"query": query, "documents": docs, "top_n": len(docs)}
	if err := c.send(ctx, http.MethodPost, c.RerankerURL+"/v1/rerank", "", in, &out); err != nil {
		return nil, err
	}
	scores := make([]float64, len(docs))
	for _, r := range out.Results {
		if r.Index >= 0 && r.Index < len(scores) {
			scores[r.Index] = r.RelevanceScore
		}
	}
	return scores, nil
}

// ErrNoReranker means stage-4 reranking is disabled.
var ErrNoReranker = errors.New("no reranker configured")

// Models lists the locally available model names.
func (c *Client) Models(ctx context.Context) ([]string, error) {
	var out struct {
		Data []struct {
			ID string `json:"id"`
		} `json:"data"`
	}
	if err := c.omlx(ctx, http.MethodGet, "/v1/models", nil, &out); err != nil {
		return nil, err
	}
	names := make([]string, len(out.Data))
	for i, m := range out.Data {
		names[i] = m.ID
	}
	return names, nil
}

// TwoStep implements the documentation's anti-hallucination pattern: the
// model first analyzes in free text (better reasoning), then a second call at
// temperature 0 converts the analysis into strict JSON decoded into out.
// It returns the free-text analysis.
func (c *Client) TwoStep(ctx context.Context, system, prompt string, schema json.RawMessage, out any) (string, error) {
	analysis, err := c.Chat(ctx, ChatRequest{System: system, Prompt: prompt, Temperature: 0.2})
	if err != nil {
		return "", err
	}
	conv := ChatRequest{
		System: "You convert an analysis into JSON. Output only JSON that matches the schema; " +
			"copy facts from the analysis and do not add anything that is not in it.",
		Prompt:      "ANALYSIS:\n" + analysis + "\n\nJSON SCHEMA:\n" + string(schema),
		Temperature: 0,
		Schema:      schema,
	}
	raw, err := c.Chat(ctx, conv)
	if err != nil {
		return analysis, err
	}
	if err := json.Unmarshal([]byte(extractJSON(raw)), out); err != nil {
		return analysis, fmt.Errorf("llm: invalid JSON from step 2: %w", err)
	}
	return analysis, nil
}

// extractJSON trims code fences or prose around a JSON object.
func extractJSON(s string) string {
	s = strings.TrimSpace(s)
	if i := strings.Index(s, "{"); i >= 0 {
		if j := strings.LastIndex(s, "}"); j > i {
			return s[i : j+1]
		}
	}
	return s
}
