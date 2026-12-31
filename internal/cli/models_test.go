package cli

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"path/filepath"
	"strings"
	"testing"

	"github.com/httpepo/kalico/internal/config"
)

const testKey = "omlx-key-of-the-test"

func omlxServer(t *testing.T, needsKey bool) *httptest.Server {
	t.Helper()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		key := strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer ")
		if needsKey && key != testKey {
			message := "API key required"
			if key != "" {
				message = "Invalid API key: " + key
			}
			w.WriteHeader(http.StatusUnauthorized)
			io.WriteString(w, `{"error": {"message": "`+message+`", "type": "authentication_error"}}`)
			return
		}
		io.WriteString(w, `{"data": [{"id": "gemma-4-12B-it-oQ4e-mtp"}, {"id": "Qwen3-14B-4bit"}, {"id": "gemma-3-12b-it-4bit"}]}`)
	}))
	t.Cleanup(server.Close)
	return server
}

func modelsProject(t *testing.T, address, keyCommand string) string {
	t.Helper()
	dir := t.TempDir()
	t.Setenv("OMLX_API_KEY", "")
	writeFile(t, filepath.Join(dir, settingsFile), "llm:\n  base_url: \""+address+"\"\n  chat_model: \"Qwen3-14B-4bit\"\n  api_key_command: \""+
		keyCommand+"\"\n", 0o600)
	return dir
}

func TestModelsGolden(t *testing.T) {
	dir := modelsProject(t, omlxServer(t, true).URL, "echo "+testKey)
	out, _, err := runInput(t, dir, "", "models", "--json")
	if err != nil {
		t.Fatal(err)
	}
	golden(t, "models.golden.json", []byte(out))
}

func TestModelsTellsWhyThereAreNone(t *testing.T) {
	broken := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		http.Error(w, "out of memory", http.StatusInternalServerError)
	}))
	defer broken.Close()
	for name, c := range map[string]struct {
		address, keyCommand string
		state               string
		models              int
		detail              string
	}{
		"the key opens it":           {omlxServer(t, true).URL, "echo " + testKey, "ready", 3, ""},
		"no key needed, none stored": {omlxServer(t, false).URL, "exit 44", "ready", 3, ""},
		"no key stored":              {omlxServer(t, true).URL, "exit 44", "unauthorized", 0, "API key required (llm.api_key_command: exit status 44)"},
		"a wrong key":                {omlxServer(t, true).URL, "echo wrong-key", "unauthorized", 0, "Invalid API key: ***"},
		"nobody listening":           {"http://127.0.0.1:9", "echo " + testKey, "unreachable", 0, "is oMLX running?"},
		"a server with a problem":    {broken.URL, "echo " + testKey, "unreachable", 0, "out of memory"},
	} {
		out, errOut, err := runInput(t, modelsProject(t, c.address, c.keyCommand), "", "models", "--json")
		if err != nil {
			t.Errorf("%s: %v", name, err)
			continue
		}
		var got modelsReport
		if err := json.Unmarshal([]byte(out), &got); err != nil {
			t.Fatal(err)
		}
		if string(got.State) != c.state || len(got.Models) != c.models || !strings.Contains(got.Detail, c.detail) || (c.detail == "") != (got.Detail == "") {
			t.Errorf("%s: %s", name, out)
		}
		if got.Models == nil || got.Current != "Qwen3-14B-4bit" || got.Recommended != config.DefaultEngine().LLM.ChatModel {
			t.Errorf("%s: %s", name, out)
		}
		if strings.Contains(out+errOut, testKey) || strings.Contains(out+errOut, "wrong-key") {
			t.Errorf("%s: the key was printed:\n%s%s", name, out, errOut)
		}
	}
}

func TestModelsText(t *testing.T) {
	address := omlxServer(t, true).URL
	out, _, err := runInput(t, modelsProject(t, address, "echo "+testKey), "", "models")
	if want := "oMLX at " + address + ": ready\n  gemma-4-12B-it-oQ4e-mtp (recommended)\n* Qwen3-14B-4bit\n  gemma-3-12b-it-4bit\n"; err != nil || out != want {
		t.Errorf("models = %q, %v; want %q", out, err, want)
	}
	out, _, err = runInput(t, modelsProject(t, "http://127.0.0.1:9", ""), "", "models")
	if err != nil || !strings.HasPrefix(out, "oMLX at http://127.0.0.1:9: unreachable\n  ") {
		t.Errorf("models without a server = %q, %v", out, err)
	}
}
