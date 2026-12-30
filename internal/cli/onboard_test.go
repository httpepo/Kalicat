package cli

import (
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

func onboardFixture(t *testing.T) string {
	t.Helper()
	dir, tools := t.TempDir(), t.TempDir()
	for name, content := range map[string]string{
		"config/master_cv.example.yaml": `personal:
  name: "Ana Souza"
  email: "ana@example.com"
skills:
  - name: "Swift"
`,
		"config/profile_rules.example.yaml": `freshness:
  same_day_only: true
workplace_rules:
  onsite_or_hybrid:
    allowed:
      - city: "San Francisco"
        country: "United States"
        require_visa_sponsorship: true
stack_rules:
  must_have_any: ["Swift"]
`,
		"config/qa_memory.example.yaml": `answers:
  - patterns: ["notice period"]
    answer: "<e.g. 30 days>"
`,
		"config/engine.yaml": `llm:
  base_url: "http://127.0.0.1:9"
  reranker_url: "http://127.0.0.1:9"
browser:
  chrome_path: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
`,
	} {
		writeFile(t, filepath.Join(dir, name), content, 0o600)
	}
	writeFile(t, filepath.Join(tools, "typst"), "#!/bin/sh\necho 'typst 0.14.2'\necho 'second line'\n", 0o755)
	t.Setenv("PATH", tools)
	return dir
}

func TestOnboardText(t *testing.T) {
	out, err := run(t, onboardFixture(t), "onboard")
	if err != nil {
		t.Fatal(err)
	}
	golden(t, "onboard.golden.txt", []byte(out))
}

func TestOnboardJSON(t *testing.T) {
	out, err := run(t, onboardFixture(t), "onboard", "--json")
	if err != nil {
		t.Fatal(err)
	}
	golden(t, "onboard.golden.json", []byte(out))
}

func TestOnboardTextWhenEverythingIsReady(t *testing.T) {
	omlx := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		io.WriteString(w, `{"data": [{"id": "test-model"}]}`)
	}))
	defer omlx.Close()
	dir := onboardFixture(t)
	for name, content := range map[string]string{
		"config/master_cv.yaml": `personal:
  name: "Ana Souza"
  email: "ana@souza.test"
skills:
  - name: "Swift"
`,
		"config/profile_rules.yaml": `freshness:
  same_day_only: true
stack_rules:
  must_have_any: ["Swift"]
`,
		"config/qa_memory.yaml": `answers:
  - patterns: ["notice period"]
    answer: "30 days"
`,
		"config/engine.yaml": `llm:
  base_url: "` + omlx.URL + `"
  chat_model: "test-model"
browser:
  chrome_path: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
matching:
  esco_skills_csv: "data/esco/skills_en.csv"
mail:
  address: "engine@souza.test"
  imap_host: "imap.souza.test"
  smtp_host: "smtp.souza.test"
  password_env: "KALICO_TEST_MAIL_PASSWORD"
`,
		"data/esco/skills_en.csv": "preferredLabel,altLabels\nSwift (computer programming),Apple Swift\n",
	} {
		writeFile(t, filepath.Join(dir, name), content, 0o600)
	}
	t.Setenv("KALICO_TEST_MAIL_PASSWORD", "test")
	for _, tool := range []string{"pdftotext", "pandoc"} {
		writeFile(t, filepath.Join(os.Getenv("PATH"), tool), "#!/bin/sh\necho '"+tool+" 1.0'\n", 0o755)
	}
	out, err := run(t, dir, "onboard")
	if err != nil {
		t.Fatal(err)
	}
	golden(t, "onboard_ready.golden.txt", []byte(strings.ReplaceAll(out, omlx.URL, "http://127.0.0.1:8000")))

	out, err = run(t, dir, "onboard", "--json")
	if err != nil {
		t.Fatal(err)
	}
	var report onboardReport
	if err := json.Unmarshal([]byte(out), &report); err != nil {
		t.Fatal(err)
	}
	var got []string
	for _, c := range report.Checks {
		got = append(got, c.ID+" "+string(c.State))
	}
	want := []string{"engine ok", "profile_rules ok", "master_cv ok", "qa_memory ok", "data ok", "database ok", "boards info", "esco ok",
		"typst ok", "pdftotext ok", "pandoc ok", "browser ok", "model ok", "mailbox ok"}
	if !slices.Equal(got, want) {
		t.Errorf("checks = %q, want %q", got, want)
	}
}
