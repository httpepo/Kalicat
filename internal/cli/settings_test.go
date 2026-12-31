package cli

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"sync"
	"testing"

	"github.com/httpepo/kalico/internal/config"
)

const settingsFile = "config/engine.yaml"

func runInput(t *testing.T, dir, stdin string, args ...string) (stdout, stderr string, err error) {
	t.Helper()
	t.Chdir(dir)
	root := newRootCmd()
	var out, errOut bytes.Buffer
	root.SetIn(strings.NewReader(stdin))
	root.SetOut(&out)
	root.SetErr(&errOut)
	root.SetArgs(args)
	err = root.ExecuteContext(t.Context())
	return out.String(), errOut.String(), err
}

func settingsProject(t *testing.T) (dir, engine string) {
	t.Helper()
	dir = t.TempDir()
	browser := filepath.Join(dir, "Google Chrome")
	writeFile(t, browser, "", 0o755)
	engine = `# Settings of the test. This comment must survive.
llm:
  base_url: "http://127.0.0.1:9"
  chat_model: "gemma-4-12B-it-oQ4e-mtp"   # the recommended one
  api_key_env: "KALICO_TEST_KEY"
  api_key_command: "echo key"

mail:
  address: "ana.vagas@example.org"
  imap_host: "imap.example.org"
  smtp_host: "smtp.example.org"
  password_env: "KALICO_TEST_PASSWORD"
  password_command: "echo password"

browser:
  chrome_path: "` + browser + `"

application:
  max_per_day: 20   # a day
  min_interval_minutes: 20
  max_interval_minutes: 40
`
	writeFile(t, filepath.Join(dir, settingsFile), engine, 0o640)
	return dir, engine
}

func TestSettingsShowGolden(t *testing.T) {
	dir, _ := settingsProject(t)
	out, _, err := runInput(t, dir, "", "settings", "show", "--json")
	if err != nil {
		t.Fatal(err)
	}
	const chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
	golden(t, "settings.golden.json", []byte(strings.ReplaceAll(out, filepath.Join(dir, "Google Chrome"), chrome)))
}

func TestSettingsShowText(t *testing.T) {
	dir, _ := settingsProject(t)
	out, _, err := runInput(t, dir, "", "settings", "show")
	if err != nil {
		t.Fatal(err)
	}
	lines := map[string]bool{}
	for line := range strings.Lines(out) {
		lines[strings.Join(strings.Fields(line), " ")] = true
	}
	for _, want := range []string{"application.max_per_day 20", "llm.has_key true", "mail.address ana.vagas@example.org"} {
		if !lines[want] {
			t.Errorf("settings show lacks %q:\n%s", want, out)
		}
	}
}

func TestSettingsShowWithoutAFileOrSecrets(t *testing.T) {
	for name, engine := range map[string]string{
		"no file":          "",
		"failing commands": "llm: {api_key_command: \"exit 44\"}\nmail: {address: a@example.org, password_command: \"exit 44\"}\n",
		"empty answers":    "llm: {api_key_command: \"true\"}\nmail: {address: a@example.org, password_command: \"true\"}\n",
		"a lost browser":   "browser: {chrome_path: \"/nowhere/chrome\"}\n",
	} {
		dir := t.TempDir()
		t.Setenv("OMLX_API_KEY", "")
		t.Setenv("JOB_ENGINE_MAIL_PASSWORD", "")
		if engine != "" {
			writeFile(t, filepath.Join(dir, settingsFile), engine, 0o600)
		}
		out, _, err := runInput(t, dir, "", "settings", "show", "--json")
		if err != nil {
			t.Errorf("%s: %v", name, err)
			continue
		}
		s := statusFields(t, []byte(out))
		llm, mail, browser := s["llm"].(map[string]any), s["mail"].(map[string]any), s["browser"].(map[string]any)
		if llm["has_key"] != false || mail["has_password"] != false || llm["chat_model"] != config.DefaultEngine().LLM.ChatModel {
			t.Errorf("%s: %s", name, out)
		}
		if name == "a lost browser" && browser["found"] != "" {
			t.Errorf("a browser that is not there was found: %v", browser)
		}
	}
}

func TestSettingsSetChangesTheFileAndPrintsTheResult(t *testing.T) {
	dir, engine := settingsProject(t)
	path := filepath.Join(dir, settingsFile)
	out, _, err := runInput(t, dir, "", "settings", "set", "--json", "application.max_per_day=35", "alerts.email=false")
	if err != nil {
		t.Fatal(err)
	}
	want := strings.Replace(engine, "max_per_day: 20 ", "max_per_day: 35 ", 1) + "\nalerts:\n  email: false\n"
	if got := cvText(t, path); got != want {
		t.Errorf("engine.yaml:\n%s\nwant:\n%s", got, want)
	}
	if info, err := os.Stat(path); err != nil || info.Mode().Perm() != 0o640 {
		t.Errorf("permissions = %v, %v; want 0640", info.Mode(), err)
	}
	shown, _, err := runInput(t, dir, "", "settings", "show", "--json")
	if err != nil || out != shown {
		t.Errorf("set printed\n%s\nbut show prints\n%s\n%v", out, shown, err)
	}
	s := statusFields(t, []byte(out))
	if n := s["application"].(map[string]any)["max_per_day"]; n != 35.0 {
		t.Errorf("max_per_day = %v", n)
	}
	noSettingsDrafts(t, dir)
}

func noSettingsDrafts(t *testing.T, dir string) {
	t.Helper()
	if left, _ := filepath.Glob(filepath.Join(dir, "config", ".*")); len(left) > 0 {
		t.Errorf("temporary files left behind: %v", left)
	}
}

func TestSettingsSetChangesAllOrNothing(t *testing.T) {
	dir, engine := settingsProject(t)
	path := filepath.Join(dir, settingsFile)
	for _, bad := range []string{"application.max_age_hours=48", "application.max_per_day=0", "application.company_cooldown_days=30", "nothing"} {
		out, _, err := runInput(t, dir, "", "settings", "set", "--json", "alerts.email=false", bad, "llm.timeout_seconds=600")
		if err == nil || out != "" || cvText(t, path) != engine {
			t.Errorf("%s: err %v, printed %q, engine.yaml:\n%s", bad, err, out, cvText(t, path))
		}
	}
	if _, _, err := runInput(t, dir, "", "settings", "set", "--json"); err == nil {
		t.Error("settings set without a setting did not fail")
	}
	noSettingsDrafts(t, dir)
}

func TestSettingsSetKeepsTheFileOfBeforeTheFirstChange(t *testing.T) {
	dir, engine := settingsProject(t)
	for n := range keptCopies + 5 {
		if _, _, err := runInput(t, dir, "", "settings", "set", fmt.Sprintf("application.max_per_day=%d", 1+n)); err != nil {
			t.Fatal(err)
		}
	}
	copies, _ := filepath.Glob(filepath.Join(dir, "data", "config_history", "engine-*.yaml"))
	if len(copies) != keptCopies || cvText(t, copies[0]) != engine {
		t.Fatalf("%d copies, want %d with the file of before first", len(copies), keptCopies)
	}
	if info, err := os.Stat(copies[0]); err != nil || info.Mode().Perm() != 0o640 {
		t.Errorf("permissions of the copy = %v, %v; want 0640", info.Mode(), err)
	}
}

func TestSettingsSetRepairsAFileTheEngineRefuses(t *testing.T) {
	dir, engine := settingsProject(t)
	path := filepath.Join(dir, settingsFile)
	broken := strings.Replace(engine, "min_interval_minutes: 20", "min_interval_minutes: 50", 1)
	writeFile(t, path, broken, 0o640)
	if _, _, err := runInput(t, dir, "", "settings", "set", "application.min_interval_minutes=20"); err != nil {
		t.Fatal(err)
	}
	if got := cvText(t, path); got != engine {
		t.Errorf("engine.yaml:\n%s", got)
	}
	copies, _ := filepath.Glob(filepath.Join(dir, "data", "config_history", "engine-*.yaml"))
	if len(copies) != 1 || cvText(t, copies[0]) != broken {
		t.Errorf("copies = %v, want the file of before", copies)
	}
}

func TestSettingsSetToTheSameValueWritesNothing(t *testing.T) {
	dir, engine := settingsProject(t)
	path := filepath.Join(dir, settingsFile)
	before, err := os.Stat(path)
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err := runInput(t, dir, "", "settings", "set", "application.max_per_day=20", "llm.chat_model=gemma-4-12B-it-oQ4e-mtp"); err != nil {
		t.Fatal(err)
	}
	after, err := os.Stat(path)
	if err != nil || !os.SameFile(before, after) || !after.ModTime().Equal(before.ModTime()) || cvText(t, path) != engine {
		t.Errorf("engine.yaml was written again: %v, %v", after, err)
	}
}

func TestSettingsSetWithoutAFile(t *testing.T) {
	dir := t.TempDir()
	if err := os.Mkdir(filepath.Join(dir, "config"), 0o755); err != nil {
		t.Fatal(err)
	}
	if _, _, err := runInput(t, dir, "", "settings", "set", "application.max_per_day=5"); err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(dir, settingsFile)
	if got := cvText(t, path); got != "application:\n  max_per_day: 5\n" {
		t.Errorf("engine.yaml = %q", got)
	}
	if info, err := os.Stat(path); err != nil || info.Mode().Perm() != 0o600 {
		t.Errorf("permissions = %v, %v; want 0600", info.Mode(), err)
	}
}

func TestSettingsSetFollowsASymlink(t *testing.T) {
	dir, engine := settingsProject(t)
	path, elsewhere := filepath.Join(dir, settingsFile), filepath.Join(t.TempDir(), "dotfiles.yaml")
	if err := errors.Join(os.Rename(path, elsewhere), os.Symlink(elsewhere, path)); err != nil {
		t.Fatal(err)
	}
	if _, _, err := runInput(t, dir, "", "settings", "set", "application.max_per_day=35"); err != nil {
		t.Fatal(err)
	}
	if target, err := os.Readlink(path); err != nil || target != elsewhere {
		t.Errorf("engine.yaml is not a link to %s any more: %q, %v", elsewhere, target, err)
	}
	if got := cvText(t, elsewhere); got != strings.Replace(engine, "max_per_day: 20 ", "max_per_day: 35 ", 1) {
		t.Errorf("the linked file:\n%s", got)
	}
}

func TestSettingsSetAtTheSameTimeKeepsEveryChange(t *testing.T) {
	dir, _ := settingsProject(t)
	t.Chdir(dir)
	changes := []string{"application.max_per_day=31", "application.max_interval_minutes=41", "application.company_cooldown_days=131",
		"application.keep_awake=false", "alerts.mac_notification=false", "alerts.email=false", "llm.chat_model=other", "llm.timeout_seconds=61"}
	var all sync.WaitGroup
	failures := make([]error, len(changes))
	for i, change := range changes {
		all.Go(func() {
			root := newRootCmd()
			root.SetOut(&bytes.Buffer{})
			root.SetErr(&bytes.Buffer{})
			root.SetArgs([]string{"settings", "set", "--config", filepath.Join(dir, "config"), change})
			failures[i] = root.ExecuteContext(t.Context())
		})
	}
	all.Wait()
	if err := errors.Join(failures...); err != nil {
		t.Fatal(err)
	}
	e, err := config.LoadEngine(filepath.Join(dir, settingsFile))
	if err != nil {
		t.Fatal(err)
	}
	var got []any
	for _, s := range config.EngineSettings {
		got = append(got, s.Value(e))
	}
	want := []any{31, 20, 41, 131, false, false, false, "http://127.0.0.1:9", "other", 61, "", filepath.Join(dir, "Google Chrome")}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("after %d changes at the same time: %v, want %v", len(changes), got, want)
	}
}

func TestSettingsShowHasEverySettingThatCanBeSet(t *testing.T) {
	dir, _ := settingsProject(t)
	out, _, err := runInput(t, dir, "", "settings", "show", "--json")
	if err != nil {
		t.Fatal(err)
	}
	var sections map[string]json.RawMessage
	if err := json.Unmarshal([]byte(out), &sections); err != nil {
		t.Fatal(err)
	}
	for _, s := range config.EngineSettings {
		section, name, _ := strings.Cut(s.Key, ".")
		var values map[string]any
		if err := json.Unmarshal(sections[section], &values); err != nil {
			t.Fatal(err)
		}
		if _, ok := values[name]; !ok {
			t.Errorf("settings show has no %s", s.Key)
		}
	}
}
