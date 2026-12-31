package config

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"go.yaml.in/yaml/v3"
)

const smallEngine = `# Settings of the test. This comment must survive.
llm:
  base_url: "http://127.0.0.1:8000"
  chat_model: gemma-4-12B-it-oQ4e-mtp   # the recommended one
  api_key_env: 'OMLX_API_KEY'

  # reranker_url: "http://127.0.0.1:8012"

application:
  max_per_day:   20        # a day
  min_interval_minutes: 20
  max_interval_minutes: 40

# The end.
`

func setAll(t *testing.T, source string, pairs ...string) (string, error) {
	t.Helper()
	edited, _, err := EditEngine([]byte(source), func(e *Engine) error {
		for _, pair := range pairs {
			if err := e.Set(pair); err != nil {
				return err
			}
		}
		return nil
	})
	return string(edited), err
}

func TestEditEngineChangesOnlyTheLinesAskedFor(t *testing.T) {
	browser := filepath.Join(t.TempDir(), "Browser: beta")
	if err := os.WriteFile(browser, nil, 0o755); err != nil {
		t.Fatal(err)
	}
	for _, c := range []struct {
		name  string
		pairs []string
		want  string
	}{
		{"what the file has", []string{"application.max_per_day=20", "llm.chat_model=gemma-4-12B-it-oQ4e-mtp"}, ``},
		{"nothing where the file has nothing", []string{"llm.reranker_url=", "browser.chrome_path="}, ``},
		{"a default the file does not have", []string{"llm.timeout_seconds=300", "application.keep_awake=true"}, `
+  timeout_seconds: 300
+  keep_awake: true`},
		{"a number", []string{"application.max_per_day=35"}, `
-  max_per_day:   20        # a day
+  max_per_day:   35        # a day`},
		{"two numbers that depend on each other", []string{"application.min_interval_minutes=50", "application.max_interval_minutes=90"}, `
-  min_interval_minutes: 20
-  max_interval_minutes: 40
+  min_interval_minutes: 50
+  max_interval_minutes: 90`},
		{"a plain text keeps its form", []string{"llm.chat_model=Qwen3-14B-4bit"}, `
-  chat_model: gemma-4-12B-it-oQ4e-mtp   # the recommended one
+  chat_model: Qwen3-14B-4bit   # the recommended one`},
		{"a text that needs quotes gets them", []string{"llm.chat_model=org/model: v2 #1"}, `
-  chat_model: gemma-4-12B-it-oQ4e-mtp   # the recommended one
+  chat_model: "org/model: v2 #1"   # the recommended one`},
		{"a text that reads as a number stays text", []string{"llm.chat_model=4"}, `
-  chat_model: gemma-4-12B-it-oQ4e-mtp   # the recommended one
+  chat_model: "4"   # the recommended one`},
		{"keys missing from their section", []string{"application.keep_awake=false", "application.company_cooldown_days=180", "llm.timeout_seconds=600"}, `
+  timeout_seconds: 600
+  company_cooldown_days: 180
+  keep_awake: false`},
		{"sections missing from the file", []string{"alerts.mac_notification=false", "browser.chrome_path=" + browser}, `
+browser:
+  chrome_path: "` + browser + `"
+
+alerts:
+  mac_notification: false
+`},
	} {
		t.Run(c.name, func(t *testing.T) {
			got, err := setAll(t, smallEngine, c.pairs...)
			if err != nil {
				t.Fatal(err)
			}
			if _, _, both := changedLines(smallEngine, got); both != c.want {
				t.Errorf("changed lines:%s\nwant:%s\nin\n%s", both, c.want, got)
			}
		})
	}
}

func TestEditEngineTurnsASwitchOffAndOnAgain(t *testing.T) {
	source := "alerts:\n  email: true   # yes\n"
	off, err := setAll(t, source, "alerts.email=false")
	if err != nil || off != "alerts:\n  email: false   # yes\n" {
		t.Fatalf("off = %q, %v", off, err)
	}
	if on, err := setAll(t, off, "alerts.email=true"); err != nil || on != source {
		t.Errorf("on again = %q, %v", on, err)
	}
}

func TestEditEngineStartsAFileThatDoesNotExist(t *testing.T) {
	got, err := setAll(t, "", "application.max_per_day=5", "alerts.email=false")
	if want := "application:\n  max_per_day: 5\n\nalerts:\n  email: false\n"; err != nil || got != want {
		t.Errorf("got %q, %v; want %q", got, err, want)
	}
}

func TestEditEngineKeepsTheExampleFile(t *testing.T) {
	example, err := os.ReadFile(filepath.Join(exampleDir, "engine.example.yaml"))
	if err != nil {
		t.Fatal(err)
	}
	got, err := setAll(t, string(example), "application.max_per_day=30", "alerts.mac_notification=false", "llm.reranker_url=http://127.0.0.1:8012")
	if err != nil {
		t.Fatal(err)
	}
	if _, _, both := changedLines(string(example), got); both != `
-  reranker_url: ""
+  reranker_url: "http://127.0.0.1:8012"
-  max_per_day: 20
+  max_per_day: 30
+alerts:
+  mac_notification: false
+` {
		t.Errorf("changed lines:%s", both)
	}
}

func TestEditEngineRefuses(t *testing.T) {
	notAProgram := filepath.Join(t.TempDir(), "notes.txt")
	if err := os.WriteFile(notAProgram, nil, 0o644); err != nil {
		t.Fatal(err)
	}
	for pair, want := range map[string]string{
		"application.max_age_hours=48":         "application.max_age_hours",
		"mail.address=ana@example.org":         "mail.address",
		"llm=x":                                `"llm"`,
		"application.max_per_day":              "key=value",
		"application.max_per_day=0":            "application.max_per_day",
		"application.max_per_day=ten":          "application.max_per_day",
		"application.max_per_day=":             "application.max_per_day",
		"application.min_interval_minutes=41":  "max_interval_minutes must be >= min_interval_minutes",
		"application.company_cooldown_days=89": "below 90",
		"alerts.email=maybe":                   "alerts.email",
		"alerts.email=":                        "alerts.email",
		"llm.base_url=127.0.0.1:8000":          "llm.base_url",
		"llm.base_url=":                        "llm.base_url",
		"llm.base_url=ftp://127.0.0.1":         "llm.base_url",
		"llm.reranker_url=localhost":           "llm.reranker_url",
		"llm.chat_model= ":                     "llm.chat_model",
		"llm.timeout_seconds=-1":               "llm.timeout_seconds",
		"browser.chrome_path=/nowhere/chrome":  "browser.chrome_path",
		"browser.chrome_path=" + notAProgram:   "browser.chrome_path",
		"browser.chrome_path=" + os.TempDir():  "browser.chrome_path",
	} {
		if got, err := setAll(t, smallEngine, "llm.timeout_seconds=600", pair); err == nil || !strings.Contains(err.Error(), want) || got != "" {
			t.Errorf("%s: %v, want an error about %s and no file, got\n%s", pair, err, want, got)
		}
	}
	for name, source := range map[string]string{
		"not YAML":       "llm: [\n",
		"an unknown key": "llm:\n  chat_modle: x\n",
	} {
		if got, err := setAll(t, source, "application.max_per_day=30"); err == nil || got != "" {
			t.Errorf("%s: %v, got %q", name, err, got)
		}
	}
	if got, err := setAll(t, "application:\n  company_cooldown_days: 30\n", "application.company_cooldown_days=120"); err != nil ||
		got != "application:\n  company_cooldown_days: 120\n" {
		t.Errorf("a wrong value could not be fixed: %q, %v", got, err)
	}
}

func TestEveryEngineSettingChangesItsOwnKeyInAnyLayout(t *testing.T) {
	example, err := os.ReadFile(filepath.Join(exampleDir, "engine.example.yaml"))
	if err != nil {
		t.Fatal(err)
	}
	browser := filepath.Join(t.TempDir(), "chrome")
	if err := os.WriteFile(browser, nil, 0o755); err != nil {
		t.Fatal(err)
	}
	values := map[string]string{"llm.base_url": "https://omlx.test:8443", "llm.chat_model": "Qwen3-14B-4bit",
		"llm.reranker_url": "http://127.0.0.1:8012", "browser.chrome_path": browser, "application.max_per_day": "30",
		"application.min_interval_minutes": "30", "application.max_interval_minutes": "60", "application.company_cooldown_days": "150",
		"llm.timeout_seconds": "450", "application.keep_awake": "false", "alerts.mac_notification": "false", "alerts.email": "false"}
	for layout, source := range map[string]string{
		"the example":       string(example),
		"small":             smallEngine,
		"nothing":           "",
		"only a comment":    "# Nothing yet.\n",
		"empty sections":    "llm:\napplication:   # soon\nalerts: {}\nbrowser:\n",
		"braces":            "llm: {chat_model: x}   # model\napplication: {max_per_day: 20, max_interval_minutes: 40}\nalerts: {email: true}\n",
		"no final newline":  "application:\n  max_per_day: 20",
		"Windows line ends": strings.ReplaceAll(smallEngine, "\n", "\r\n"),
	} {
		for _, s := range EngineSettings {
			value, ok := values[s.Key]
			if !ok {
				t.Fatalf("no value to try %s with", s.Key)
			}
			got, err := setAll(t, source, s.Key+"="+value)
			if err != nil {
				t.Errorf("%s in %s: %v", s.Key, layout, err)
				continue
			}
			var file map[string]map[string]any
			if err := yaml.Unmarshal([]byte(got), &file); err != nil {
				t.Fatal(err)
			}
			section, name, _ := strings.Cut(s.Key, ".")
			if written := file[section][name]; fmt.Sprint(written) != value {
				t.Errorf("%s in %s: the file has %v, want %s:\n%s", s.Key, layout, written, value, got)
			}
			e, err := parseEngine(EngineFile, []byte(got))
			if err != nil || fmt.Sprint(s.Value(e)) != value {
				t.Errorf("%s in %s reads %v, %v; want %s", s.Key, layout, s.Value(e), err, value)
			}
			if removed, added, both := changedLines(source, got); len(removed) > 1 || len(added) > 4 {
				t.Errorf("%s in %s changed more than its line:%s", s.Key, layout, both)
			}
			if again, err := setAll(t, got, s.Key+"="+value); err != nil || again != got {
				t.Errorf("%s in %s: setting it again changed the file, %v", s.Key, layout, err)
			}
		}
	}
}
