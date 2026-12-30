package cli

import (
	"bytes"
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/httpepo/kalico/internal/db"
)

func cycleFixture(t *testing.T) {
	t.Helper()
	dir := t.TempDir()
	engine := "llm:\n  base_url: \"http://127.0.0.1:9\"\napplication:\n  keep_awake: false\nsources:\n"
	for _, source := range []string{"greenhouse", "lever", "ashby", "workable", "smartrecruiters", "recruitee", "personio", "teamtailor",
		"himalayas", "remoteok", "jobicy", "arbeitnow", "workingnomads", "weworkremotely", "hackernews", "remotive", "discovery"} {
		engine += "  " + source + ": {enabled: false}\n"
	}
	for name, content := range map[string]string{
		"engine.yaml":        engine,
		"profile_rules.yaml": "freshness:\n  same_day_only: true\nstack_rules:\n  must_have_any: [\"Swift\"]\n",
		"master_cv.yaml":     "personal:\n  name: \"Ana Souza\"\n  email: \"ana@souza.test\"\nskills:\n  - name: \"Swift\"\n",
	} {
		writeFile(t, filepath.Join(dir, "config", name), content, 0o600)
	}
	t.Chdir(dir)
}

func runCycle(t *testing.T, whenCollected func(stop context.CancelFunc)) (stderr string, err error) {
	t.Helper()
	ctx, stop := context.WithCancel(t.Context())
	defer stop()
	root := newRootCmd()
	var errOut bytes.Buffer
	root.SetErr(&errOut)
	root.SetOut(writerFunc(func(p []byte) (int, error) {
		if bytes.Contains(p, []byte("SOURCE")) {
			whenCollected(stop)
		}
		return len(p), nil
	}))
	root.SetArgs([]string{"cycle", "--every", "2h", "--count", "1"})
	err = root.ExecuteContext(ctx)
	return errOut.String(), err
}

type writerFunc func(p []byte) (int, error)

func (f writerFunc) Write(p []byte) (int, error) { return f(p) }

func lastCycle(t *testing.T) db.Cycle {
	t.Helper()
	store, err := db.Open(context.Background(), filepath.Join("data", "jobs.db"))
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	c, _, err := store.LastCycle(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	return c
}

func TestCycleIsSavedAtItsStartAndEnd(t *testing.T) {
	cycleFixture(t)
	before := time.Now()
	var during db.Cycle
	if _, err := runCycle(t, func(context.CancelFunc) { during = lastCycle(t) }); err != nil {
		t.Fatal(err)
	}
	if during.StartedAt.Before(before) || !during.FinishedAt.IsZero() || !during.NextAt.IsZero() || during.Error != "" {
		t.Errorf("while it runs = %+v, want only the start", during)
	}
	c := lastCycle(t)
	if !c.StartedAt.Equal(during.StartedAt) || c.FinishedAt.Before(c.StartedAt) || !c.NextAt.Equal(c.StartedAt.Add(2*time.Hour)) || c.Error != "" {
		t.Errorf("after it ends = %+v, want it finished without error and the next 2h after %v", c, during.StartedAt)
	}
}

const unreachableMailbox = "mail:\n  address: \"engine@kalico.test\"\n  imap_host: \"127.0.0.1\"\n  imap_port: 9\n" +
	"  smtp_host: \"127.0.0.1\"\n  password_command: \"echo secret\"\n"

func addMailbox(t *testing.T) {
	t.Helper()
	path := filepath.Join("config", "engine.yaml")
	engine, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	writeFile(t, path, string(engine)+unreachableMailbox, 0o600)
}

func TestCycleSavesTheFailureOfTheReplyCheckWithTheOthers(t *testing.T) {
	const mailboxFailed = "replies failed: imap 127.0.0.1:9: dial tcp 127.0.0.1:9: connect: connection refused"
	for _, c := range []struct {
		name, rules, want string
	}{
		{"alone", "", mailboxFailed},
		{"after collect and match", "freshness: {same_day_only: true}\n",
			"collect failed: profile_rules.yaml: stack_rules.must_have_any must list at least one technology\n" +
				"match failed: profile_rules.yaml: stack_rules.must_have_any must list at least one technology\n" + mailboxFailed},
	} {
		t.Run(c.name, func(t *testing.T) {
			cycleFixture(t)
			addMailbox(t)
			if c.rules != "" {
				writeFile(t, filepath.Join("config", "profile_rules.yaml"), c.rules, 0o600)
			}
			if _, err := runCycle(t, func(context.CancelFunc) {}); err != nil {
				t.Fatalf("cycle = %v, want it to go on", err)
			}
			saved := lastCycle(t)
			if saved.Error != c.want {
				t.Errorf("saved error:\n%s\nwant:\n%s", saved.Error, c.want)
			}
			if saved.FinishedAt.Before(saved.StartedAt) || !saved.NextAt.Equal(saved.StartedAt.Add(2*time.Hour)) {
				t.Errorf("saved cycle = %+v, want its start, end and next time", saved)
			}
		})
	}
}

func TestCycleWithoutAMailboxLooksForNoReplies(t *testing.T) {
	cycleFixture(t)
	if _, err := runCycle(t, func(context.CancelFunc) {}); err != nil {
		t.Fatal(err)
	}
	store, err := db.Open(t.Context(), filepath.Join("data", "jobs.db"))
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	if at, checked, err := store.RepliesReadUntil(t.Context()); err != nil || checked {
		t.Errorf("replies read until %v, %v; want no check at all", at, err)
	}
	if c := lastCycle(t); c.FinishedAt.IsZero() || c.Error != "" {
		t.Errorf("cycle = %+v, want it finished without error", c)
	}
}

func TestCycleSavesWhatFailed(t *testing.T) {
	for _, c := range []struct {
		name, file, content, want string
	}{
		{"match", "master_cv.yaml", "personal: {name: \"Ana Souza\", email: \"ana@souza.test\"}\n",
			"match failed: master_cv.yaml: at least one skill is required"},
		{"collect and match", "profile_rules.yaml", "freshness: {same_day_only: true}\n",
			"collect failed: profile_rules.yaml: stack_rules.must_have_any must list at least one technology\n" +
				"match failed: profile_rules.yaml: stack_rules.must_have_any must list at least one technology"},
	} {
		t.Run(c.name, func(t *testing.T) {
			cycleFixture(t)
			writeFile(t, filepath.Join("config", c.file), c.content, 0o600)
			if _, err := runCycle(t, func(context.CancelFunc) {}); err != nil {
				t.Fatalf("cycle = %v, want it to go on", err)
			}
			if saved := lastCycle(t); saved.FinishedAt.IsZero() || saved.Error != c.want {
				t.Errorf("saved cycle = %+v, want it finished with the error:\n%s", saved, c.want)
			}
		})
	}
}

func TestAStoppedCycleIsNotSavedAsFinished(t *testing.T) {
	cycleFixture(t)
	if _, err := runCycle(t, func(stop context.CancelFunc) { stop() }); err != nil {
		t.Fatal(err)
	}
	if saved := lastCycle(t); saved.StartedAt.IsZero() || !saved.FinishedAt.IsZero() {
		t.Errorf("stopped cycle = %+v, want only its start", saved)
	}
}

func TestCycleGoesOnWhenItCannotBeSaved(t *testing.T) {
	cycleFixture(t)
	store, err := db.Open(t.Context(), filepath.Join("data", "jobs.db"))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := store.SQL().Exec(`ALTER TABLE kv RENAME TO kv_gone`); err != nil {
		t.Fatal(err)
	}
	store.Close()
	collected := false
	stderr, err := runCycle(t, func(context.CancelFunc) { collected = true })
	if err != nil || !collected {
		t.Errorf("cycle = %v, collected %v; want it to collect anyway", err, collected)
	}
	if !strings.Contains(stderr, "level=WARN msg=\"cycle not saved") {
		t.Errorf("no warning about the cycle that was not saved:\n%s", stderr)
	}
}
