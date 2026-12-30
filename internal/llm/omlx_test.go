package llm

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"
)

func answer(w http.ResponseWriter, content, finish string) {
	json.NewEncoder(w).Encode(map[string]any{"choices": []any{map[string]any{
		"message": map[string]any{"role": "assistant", "content": content}, "finish_reason": finish}}})
}

func serve(t *testing.T, h http.HandlerFunc) *Client {
	t.Helper()
	srv := httptest.NewServer(h)
	t.Cleanup(srv.Close)
	c := New(srv.URL+"/", "gemma", srv.URL, 5*time.Second)
	c.APIKey = func(context.Context) (string, error) { return "secret", nil }
	return c
}

func TestTwoStepModelsAndRerank(t *testing.T) {
	c := serve(t, func(w http.ResponseWriter, r *http.Request) {
		var in struct {
			Model          string `json:"model"`
			ResponseFormat struct {
				Type       string `json:"type"`
				JSONSchema struct {
					Schema json.RawMessage `json:"schema"`
				} `json:"json_schema"`
			} `json:"response_format"`
		}
		json.NewDecoder(r.Body).Decode(&in)
		if auth := r.Header.Get("Authorization"); (r.URL.Path == "/v1/rerank") != (auth == "") {
			t.Errorf("%s got Authorization %q: only oMLX may receive its key", r.URL.Path, auth)
		}
		switch r.URL.Path {
		case "/v1/chat/completions":
			if in.Model != "gemma" {
				t.Errorf("model = %q", in.Model)
			}
			if in.ResponseFormat.Type == "" {
				answer(w, " Strong fit: Swift, SwiftUI.\n", "stop")
				return
			}
			if in.ResponseFormat.Type != "json_schema" || string(in.ResponseFormat.JSONSchema.Schema) != `{"type":"object"}` {
				t.Errorf("response_format = %+v", in.ResponseFormat)
			}
			answer(w, "```json\n{\"category\":\"ALTA_ADERENCIA\",\"confidence\":0.9}\n```", "stop")
		case "/v1/models":
			w.Write([]byte(`{"object":"list","data":[{"id":"gemma"},{"id":"other"}]}`))
		case "/v1/rerank":
			w.Write([]byte(`{"results":[{"index":1,"relevance_score":0.9},{"index":0,"relevance_score":0.1}]}`))
		}
	})
	ctx := context.Background()

	var out struct {
		Category   string  `json:"category"`
		Confidence float64 `json:"confidence"`
	}
	analysis, err := c.TwoStep(ctx, "sys", "job", json.RawMessage(`{"type":"object"}`), &out)
	if err != nil {
		t.Fatal(err)
	}
	if analysis != "Strong fit: Swift, SwiftUI." || out.Category != "ALTA_ADERENCIA" || out.Confidence != 0.9 {
		t.Errorf("analysis=%q out=%+v", analysis, out)
	}
	if models, err := c.Models(ctx); err != nil || !slices.Equal(models, []string{"gemma", "other"}) {
		t.Errorf("models = %v, %v", models, err)
	}
	if scores, err := c.Rerank(ctx, "q", []string{"x", "y"}); err != nil || scores[1] != 0.9 {
		t.Errorf("rerank = %v, %v", scores, err)
	}
	if _, err := New(c.BaseURL, "m", "", time.Second).Rerank(ctx, "q", nil); err != ErrNoReranker {
		t.Errorf("no reranker = %v", err)
	}
	if got := extractJSON("Sure! {\"a\":1} done"); got != `{"a":1}` {
		t.Errorf("extractJSON = %q", got)
	}
}

func TestChatReportsEveryFailure(t *testing.T) {
	cases := map[string]struct {
		reply  http.HandlerFunc
		status int
		want   string
	}{
		"refused key": {func(w http.ResponseWriter, _ *http.Request) {
			w.WriteHeader(http.StatusUnauthorized)
			w.Write([]byte(`{"error":{"message":"API key required","type":"authentication_error"}}`))
		}, http.StatusUnauthorized, "API key required"},
		"failure after the 200 status line": {func(w http.ResponseWriter, _ *http.Request) {
			w.Write([]byte(`   {"error":{"message":"not enough memory","code":400}}`))
		}, http.StatusOK, "not enough memory"},
		"plain text error": {func(w http.ResponseWriter, _ *http.Request) {
			http.Error(w, "bad gateway", http.StatusBadGateway)
		}, http.StatusBadGateway, "bad gateway"},
		"cut answer": {func(w http.ResponseWriter, _ *http.Request) { answer(w, "half an ans", "length") }, 0, "cut at the token limit"},
		"no answer":  {func(w http.ResponseWriter, _ *http.Request) { w.Write([]byte(`{"choices":[]}`)) }, 0, "without a message"},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			_, err := serve(t, tc.reply).Chat(context.Background(), ChatRequest{Prompt: "hi"})
			if err == nil || !strings.Contains(err.Error(), tc.want) {
				t.Fatalf("err = %v, want %q", err, tc.want)
			}
			var refused *APIError
			if errors.As(err, &refused) != (tc.status != 0) || (refused != nil && refused.Status != tc.status) {
				t.Errorf("err = %#v, want status %d", err, tc.status)
			}
		})
	}
}

func TestTheCapOnAnAnswerReachesTheServer(t *testing.T) {
	var sent []map[string]any
	c := serve(t, func(w http.ResponseWriter, r *http.Request) {
		var in map[string]any
		json.NewDecoder(r.Body).Decode(&in)
		sent = append(sent, in)
		answer(w, "Once upon", "length")
	})
	if _, err := c.Chat(context.Background(), ChatRequest{Prompt: "hi", MaxTokens: 10}); !errors.Is(err, ErrCutAnswer) {
		t.Errorf("err = %v, want ErrCutAnswer", err)
	}
	c.Chat(context.Background(), ChatRequest{Prompt: "hi"})
	if len(sent) != 2 || sent[0]["max_tokens"] != 10.0 {
		t.Fatalf("requests = %v, want max_tokens 10 in the first", sent)
	}
	if limit, set := sent[1]["max_tokens"]; set {
		t.Errorf("a request without a cap sent max_tokens %v", limit)
	}
}

func TestUnavailableKeyAndServer(t *testing.T) {
	c := serve(t, func(http.ResponseWriter, *http.Request) { t.Error("a request went out without its key") })
	c.APIKey = func(context.Context) (string, error) { return "", errors.New("llm.api_key_command: exit status 44") }
	if _, err := c.Models(context.Background()); err == nil || strings.Contains(err.Error(), "running") {
		t.Errorf("err = %v, want only the key failure", err)
	}
	down := New("http://127.0.0.1:9", "m", "", time.Second)
	if _, err := down.Models(context.Background()); err == nil || !strings.Contains(err.Error(), "is oMLX running?") {
		t.Errorf("err = %v", err)
	}
}

func TestWaitsWhenOMLXIsOutOfMemory(t *testing.T) {
	const outOfMemory = `{"error":{"message":"Request aborted during generation","code":"prefill_memory_aborted"}}`
	cases := map[string]struct {
		failure  string
		failures int
		requests int
		ok       bool
	}{
		"memory comes back":      {outOfMemory, 2, 3, true},
		"memory never comes":     {outOfMemory, 99, 3, false},
		"another error is final": {`{"error":{"message":"bad schema","code":"invalid_schema"}}`, 1, 1, false},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			requests := 0
			c := serve(t, func(w http.ResponseWriter, _ *http.Request) {
				if requests++; requests <= tc.failures {
					w.Write([]byte(tc.failure))
					return
				}
				answer(w, "done", "stop")
			})
			c.MemoryWaits = []time.Duration{time.Millisecond, time.Millisecond}
			text, err := c.Chat(context.Background(), ChatRequest{Prompt: "hi"})
			if (err == nil) != tc.ok || (tc.ok && text != "done") || requests != tc.requests {
				t.Errorf("answer %q, err %v after %d requests, want ok=%v after %d", text, err, requests, tc.ok, tc.requests)
			}
		})
	}
	c := serve(t, func(w http.ResponseWriter, _ *http.Request) { w.Write([]byte(outOfMemory)) })
	ctx, cancel := context.WithTimeout(context.Background(), 50*time.Millisecond)
	defer cancel()
	if _, err := c.Chat(ctx, ChatRequest{Prompt: "hi"}); !errors.Is(err, context.DeadlineExceeded) {
		t.Errorf("err = %v: a cancelled job must not keep waiting for memory", err)
	}
}
