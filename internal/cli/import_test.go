package cli

import (
	"bytes"
	"context"
	"database/sql"
	"fmt"
	"io/fs"
	"maps"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/httpepo/kalico/internal/db"
	"github.com/httpepo/kalico/internal/job"
)

func kalicoFolder(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	for name, content := range map[string]string{
		"config/engine.yaml":                "llm:\n  base_url: \"http://127.0.0.1:9\"\n",
		"config/profile_rules.example.yaml": "freshness: {same_day_only: true}\nstack_rules: {must_have_any: [\"Swift\"]}\n",
		"config/templates/ats_resume.typ":   "#let data = json(\"data.json\")\n",
		"data/resumes/Acme.pdf":             "%PDF-1.7 Acme",
		"data/logs/apply.log":               "apply daemon started\n",
	} {
		writeFile(t, filepath.Join(dir, name), content, 0o600)
	}
	return dir
}

func files(t *testing.T, dir string) map[string]string {
	t.Helper()
	found := map[string]string{}
	if err := filepath.WalkDir(dir, func(path string, e fs.DirEntry, err error) error {
		if err != nil || !e.Type().IsRegular() {
			return err
		}
		content, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		info, err := e.Info()
		if err != nil {
			return err
		}
		name, err := filepath.Rel(dir, path)
		found[name] = fmt.Sprintf("%v %s", info.Mode(), content)
		return err
	}); err != nil {
		t.Fatal(err)
	}
	return found
}

func TestImportBringsAFolderInUse(t *testing.T) {
	ctx := context.Background()
	source, here, elsewhere := kalicoFolder(t), t.TempDir(), t.TempDir()
	writeFile(t, filepath.Join(elsewhere, "cv.yaml"), "personal: {name: \"Ana Souza\"}\n", 0o640)
	writeFile(t, filepath.Join(source, "data", "tool.sh"), "#!/bin/sh\n", 0o700)
	writeFile(t, filepath.Join(source, "data", "browser_profile", "Default", "Cookies"), "cookies", 0o600)
	writeFile(t, filepath.Join(source, "data", "browser_profile", "SingletonCookie"), "1", 0o600)
	for link, target := range map[string]string{
		"config/master_cv.yaml":              filepath.Join(elsewhere, "cv.yaml"),
		"data/browser_profile/SingletonLock": "ana.local-123",
		"data/browser_profile/RunningChrome": "131.0.1",
		"data/linked_folder":                 elsewhere,
	} {
		if err := os.Symlink(target, filepath.Join(source, link)); err != nil {
			t.Fatal(err)
		}
	}
	t.Chdir(filepath.Join(source, "data"))
	socket, err := net.Listen("unix", "agent.sock")
	if err != nil {
		t.Fatal(err)
	}
	defer socket.Close()

	database := filepath.Join(source, "data", "jobs.db")
	store, err := db.Open(ctx, database)
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	if err := os.Chmod(database, 0o600); err != nil {
		t.Fatal(err)
	}
	acme := &job.Job{Posting: job.Posting{Source: "lever", ExternalID: "1", Company: "Acme Rocket Co", Title: "Senior iOS Engineer"},
		Status: job.StatusQueued, ResumePath: "data/resumes/Acme.pdf"}
	if err := store.InsertJob(ctx, acme); err != nil {
		t.Fatal(err)
	}
	mainFile, err := os.ReadFile(database)
	if err != nil {
		t.Fatal(err)
	}
	if bytes.Contains(mainFile, []byte("Acme Rocket Co")) {
		t.Fatal("the job is already in jobs.db: the test needs it only in the WAL")
	}

	out, err := run(t, here, "import", source)
	if err != nil {
		t.Fatal(err)
	}
	if out != "data: 5 file(s) copied\nconfig: 4 file(s) copied\n" {
		t.Errorf("output = %q", out)
	}
	want := files(t, source)
	for _, name := range []string{"data/jobs.db", "data/jobs.db-wal", "data/jobs.db-shm", "data/browser_profile/SingletonCookie"} {
		delete(want, name)
	}
	want["config/master_cv.yaml"] = "-rw-r----- personal: {name: \"Ana Souza\"}\n"
	got := files(t, here)
	if !strings.HasPrefix(got["data/jobs.db"], "-rw------- SQLite format 3") {
		t.Errorf("data/jobs.db = %.40q, want a private database", got["data/jobs.db"])
	}
	delete(got, "data/jobs.db")
	if !maps.Equal(got, want) {
		t.Errorf("imported files:\n%q\nwant:\n%q", got, want)
	}
	if after, err := os.ReadFile(database); err != nil || !bytes.Equal(after, mainFile) {
		t.Errorf("the import changed the source database (%v)", err)
	}

	t.Chdir(here)
	copied, err := db.Open(ctx, filepath.Join("data", "jobs.db"))
	if err != nil {
		t.Fatal(err)
	}
	defer copied.Close()
	j, err := copied.GetJob(ctx, acme.ID)
	if err != nil || j == nil || j.Company != "Acme Rocket Co" {
		t.Fatalf("imported job = %+v, %v", j, err)
	}
	if resume, err := os.ReadFile(j.ResumePath); err != nil || string(resume) != "%PDF-1.7 Acme" {
		t.Errorf("resume of the imported job = %q, %v", resume, err)
	}
}

func TestImportRefusesAndChangesNothing(t *testing.T) {
	source := kalicoFolder(t)
	empty := t.TempDir()
	for _, c := range []struct {
		name, here, from, want string
	}{
		{"a resume is here", "config/master_cv.yaml", source, "config/master_cv.yaml already exists"},
		{"a database is here", "data/jobs.db", source, "data/jobs.db already exists"},
		{"no config folder", "notes.txt", empty, "has no config folder"},
		{"no such folder", "notes.txt", filepath.Join(empty, "gone"), "no such file"},
		{"the current folder", "config/engine.yaml", ".", "current folder"},
	} {
		t.Run(c.name, func(t *testing.T) {
			here := t.TempDir()
			writeFile(t, filepath.Join(here, c.here), "mine", 0o600)
			writeFile(t, filepath.Join(here, importUnfinished, "config", "engine.yaml"), "left by a crash", 0o600)
			before := files(t, here)
			out, err := run(t, here, "import", c.from)
			if err == nil || !strings.Contains(err.Error(), c.want) || out != "" {
				t.Errorf("import = %q, %v; want a refusal with %q", out, err, c.want)
			}
			if after := files(t, here); !maps.Equal(after, before) {
				t.Errorf("the refusal changed the folder:\n%q\nbefore:\n%q", after, before)
			}
		})
	}
}

func TestImportRunsAgainAfterACrash(t *testing.T) {
	source := kalicoFolder(t)
	want := files(t, source)
	for _, c := range []struct {
		name string
		left map[string]string
	}{
		{"while copying", map[string]string{importUnfinished + "/data/resumes/Acme.pdf": "%PDF-1", importUnfinished + "/config/old.yaml": "half"}},
		{"before anything went into place", map[string]string{importReady + "/data/old.pdf": "old", importReady + "/config/old.yaml": "old"}},
		{"between data and config", map[string]string{
			"data/resumes/Acme.pdf": "%PDF-1.7 Acme", "data/logs/apply.log": "apply daemon started\n",
			importReady + "/config/engine.yaml":                "llm:\n  base_url: \"http://127.0.0.1:9\"\n",
			importReady + "/config/profile_rules.example.yaml": "freshness: {same_day_only: true}\nstack_rules: {must_have_any: [\"Swift\"]}\n",
			importReady + "/config/templates/ats_resume.typ":   "#let data = json(\"data.json\")\n",
		}},
	} {
		t.Run(c.name, func(t *testing.T) {
			here := t.TempDir()
			for name, content := range c.left {
				writeFile(t, filepath.Join(here, name), content, 0o600)
			}
			if out, err := run(t, here, "import", source); err != nil {
				t.Fatalf("import = %q, %v", out, err)
			}
			if got := files(t, here); !maps.Equal(got, want) {
				t.Errorf("files after the second import:\n%q\nwant:\n%q", got, want)
			}
		})
	}
}

func TestImportFinishesWhatACrashCutAfterTheDatabase(t *testing.T) {
	here := t.TempDir()
	writeFile(t, filepath.Join(here, "data", "jobs.db"), "the imported database", 0o600)
	writeFile(t, filepath.Join(here, importReady, "config", "master_cv.yaml"), "the imported resume", 0o600)
	if _, err := run(t, here, "import", kalicoFolder(t)); err != nil {
		t.Fatal(err)
	}
	want := map[string]string{"data/jobs.db": "-rw------- the imported database", "config/master_cv.yaml": "-rw------- the imported resume"}
	if got := files(t, here); !maps.Equal(got, want) {
		t.Errorf("files = %q, want %q", got, want)
	}
}

func TestImportStartsFromTheExamples(t *testing.T) {
	examples, here := t.TempDir(), t.TempDir()
	for name, content := range map[string]string{
		"master_cv.example.yaml":     "personal: {name: \"Ana Souza\", email: \"ana@example.com\"}\nskills: [{name: \"Swift\"}]\n",
		"profile_rules.example.yaml": "freshness: {same_day_only: true}\nstack_rules: {must_have_any: [\"Swift\"]}\n",
		"qa_memory.example.yaml":     "answers: []\n",
		"engine.example.yaml":        "llm:\n  base_url: \"http://127.0.0.1:9\"\n",
		"templates/ats_resume.typ":   "#let data = json(\"data.json\")\n",
	} {
		writeFile(t, filepath.Join(examples, "config", name), content, 0o444)
	}
	if err := os.Chmod(filepath.Join(examples, "config"), 0o555); err != nil {
		t.Fatal(err)
	}
	defer os.Chmod(filepath.Join(examples, "config"), 0o755)
	for range 2 {
		out, err := run(t, here, "import", examples)
		if err != nil || out != "data: 0 file(s) copied\nconfig: 5 file(s) copied\n" {
			t.Fatalf("import = %q, %v", out, err)
		}
	}
	if out, err := run(t, here, "onboard", "--json"); err != nil || !fileExists(filepath.Join(here, "config", "master_cv.yaml")) {
		t.Errorf("onboard after the import = %v\n%s", err, out)
	}
}

func TestAFailedImportLeavesNothingBehind(t *testing.T) {
	source, here := kalicoFolder(t), t.TempDir()
	writeFile(t, filepath.Join(source, "data", "jobs.db"), strings.Repeat("not a database ", 100), 0o600)
	if out, err := run(t, here, "import", source); err == nil || !strings.Contains(err.Error(), "jobs.db") {
		t.Errorf("import of a broken database = %q, %v; want an error that names it", out, err)
	}
	if left, err := os.ReadDir(here); err != nil || len(left) != 0 {
		t.Errorf("left behind: %v, %v", left, err)
	}
}

func TestAStoppedImportLeavesNothingBehind(t *testing.T) {
	source, here := kalicoFolder(t), t.TempDir()
	t.Chdir(here)
	ctx, stop := context.WithCancel(t.Context())
	stop()
	root := newRootCmd()
	root.SetErr(new(bytes.Buffer))
	root.SetArgs([]string{"import", source})
	if err := root.ExecuteContext(ctx); err == nil {
		t.Error("a stopped import reports success")
	}
	if left, err := os.ReadDir(here); err != nil || len(left) != 0 {
		t.Errorf("left behind: %v, %v", left, err)
	}
}

func TestImportNeverReplacesADatabaseCreatedMeanwhile(t *testing.T) {
	source, here := kalicoFolder(t), t.TempDir()
	conn, err := sql.Open("sqlite", filepath.Join(source, "data", "jobs.db"))
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	conn.SetMaxOpenConns(1)
	for _, statement := range []string{`CREATE TABLE jobs (id INTEGER PRIMARY KEY)`, `BEGIN EXCLUSIVE`} {
		if _, err := conn.Exec(statement); err != nil {
			t.Fatal(err)
		}
	}
	done := make(chan error, 1)
	go func() {
		_, err := run(t, here, "import", source)
		done <- err
	}()
	copied := filepath.Join(here, importUnfinished, "data", "resumes", "Acme.pdf")
	for deadline := time.Now().Add(5 * time.Second); !fileExists(copied); time.Sleep(5 * time.Millisecond) {
		if time.Now().After(deadline) {
			t.Fatal("the import did not reach the database")
		}
	}
	writeFile(t, filepath.Join(here, "data", "jobs.db"), "created meanwhile", 0o600)
	if _, err := conn.Exec(`COMMIT`); err != nil {
		t.Fatal(err)
	}
	if err := <-done; err == nil || !strings.Contains(err.Error(), "data/jobs.db already exists") {
		t.Errorf("import = %v, want a refusal", err)
	}
	if got := files(t, here); !maps.Equal(got, map[string]string{"data/jobs.db": "-rw------- created meanwhile"}) {
		t.Errorf("files = %q, want only the database created meanwhile", got)
	}
}
