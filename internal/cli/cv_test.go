package cli

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"github.com/httpepo/kalico/internal/config"
)

const (
	cvFile   = "config/master_cv.yaml"
	oldPhone = `phone: "+55 41 90000-0000"`
	newPhone = `phone: "+55 11 91111-1111"`
)

func cvProject(t *testing.T) string {
	t.Helper()
	resume, err := os.ReadFile(filepath.Join("..", "config", "testdata", "master_cv.yaml"))
	if err != nil {
		t.Fatal(err)
	}
	t.Chdir(project(t))
	writeCV(t, string(resume))
	return string(resume)
}

func writeCV(t *testing.T, resume string) {
	t.Helper()
	if err := os.WriteFile(cvFile, []byte(resume), 0o600); err != nil {
		t.Fatal(err)
	}
}

func cvText(t *testing.T, path string) string {
	t.Helper()
	data, err := os.ReadFile(path)
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

func runCV(t *testing.T, stdin, command string) ([]byte, error) {
	t.Helper()
	root := newRootCmd()
	var out bytes.Buffer
	root.SetIn(strings.NewReader(stdin))
	root.SetOut(&out)
	root.SetErr(io.Discard)
	root.SetArgs([]string{"cv", command})
	err := root.ExecuteContext(t.Context())
	return out.Bytes(), err
}

func shownCV(t *testing.T) *cvReport {
	t.Helper()
	out, err := runCV(t, "", "show")
	if err != nil {
		t.Fatal(err)
	}
	var report cvReport
	if err := json.Unmarshal(out, &report); err != nil {
		t.Fatalf("%v:\n%s", err, out)
	}
	return &report
}

func sendCV(t *testing.T, report *cvReport) (saved cvSaved, err error) {
	t.Helper()
	edit, err := json.Marshal(report)
	if err != nil {
		t.Fatal(err)
	}
	out, err := runCV(t, string(edit), "save")
	if err == nil {
		err = json.Unmarshal(out, &saved)
	}
	return saved, err
}

func TestCVShowGolden(t *testing.T) {
	cvProject(t)
	out, err := runCV(t, "", "show")
	if err != nil {
		t.Fatal(err)
	}
	golden(t, "cv.golden.json", out)

	present := map[string]bool{}
	var visit func(reflect.Value)
	visit = func(v reflect.Value) {
		switch v.Kind() {
		case reflect.Struct:
			for f, field := range v.Fields() {
				if f.Tag.Get("json") != "-" {
					name := v.Type().Name() + "." + f.Name
					present[name] = present[name] || !field.IsZero() && (field.Kind() != reflect.Slice || field.Len() > 0)
					visit(field)
				}
			}
		case reflect.Slice:
			for i := range v.Len() {
				visit(v.Index(i))
			}
		}
	}
	visit(reflect.ValueOf(*shownCV(t).CV))
	for name, ok := range present {
		if !ok {
			t.Errorf("the golden resume has no %s: the app reads the same file and would not know it", name)
		}
	}
}

func TestCVSaveChangesOnlyTheEdit(t *testing.T) {
	resume := cvProject(t)
	if err := os.Chmod(cvFile, 0o640); err != nil {
		t.Fatal(err)
	}
	report := shownCV(t)
	report.CV.Personal.Phone = "+55 11 91111-1111"
	saved, err := sendCV(t, report)
	if err != nil {
		t.Fatal(err)
	}
	if got := cvText(t, cvFile); got != strings.Replace(resume, oldPhone, newPhone, 1) {
		t.Errorf("master_cv.yaml changed beyond the phone:\n%s", got)
	}
	if want := (cvSaved{Schema: 1, Saved: true, Version: shownCV(t).Version}); !reflect.DeepEqual(saved, want) || saved.Version == report.Version {
		t.Errorf("save printed %+v, want %+v", saved, want)
	}
	copies, _ := filepath.Glob("data/cv_history/master_cv-*.yaml")
	if len(copies) != 1 || cvText(t, copies[0]) != resume {
		t.Fatalf("the previous resume is not in %v", copies)
	}
	for _, path := range []string{cvFile, copies[0]} {
		if info, err := os.Stat(path); err != nil || info.Mode().Perm() != 0o640 {
			t.Errorf("%s has permissions %v, %v; want those of the resume, 0640", path, info.Mode(), err)
		}
	}
	noCVDrafts(t)
}

func noCVDrafts(t *testing.T) {
	t.Helper()
	for _, pattern := range []string{"config/.*", "data/cv_history/.*"} {
		if left, _ := filepath.Glob(pattern); len(left) > 0 {
			t.Errorf("temporary files left behind: %v", left)
		}
	}
}

func TestCVSaveWithoutAnEditWritesNothing(t *testing.T) {
	resume := cvProject(t)
	before, err := os.Stat(cvFile)
	if err != nil {
		t.Fatal(err)
	}
	report := shownCV(t)
	saved, err := sendCV(t, report)
	if err != nil || !saved.Saved || saved.Version != report.Version {
		t.Fatalf("save = %+v, %v", saved, err)
	}
	after, err := os.Stat(cvFile)
	if err != nil || !os.SameFile(before, after) || !after.ModTime().Equal(before.ModTime()) || cvText(t, cvFile) != resume {
		t.Errorf("the resume was written again: %v, %v", after, err)
	}
	if fileExists("data/cv_history") {
		t.Error("a copy was made of a resume that did not change")
	}
}

func TestCVSaveRefusesAndWritesNothing(t *testing.T) {
	const broken = "personal: [\n"
	valid := cvProject(t)
	edit := func(change func(*cvReport)) string {
		report := shownCV(t)
		change(report)
		data, err := json.Marshal(report)
		if err != nil {
			t.Fatal(err)
		}
		return string(data)
	}
	phone := edit(func(r *cvReport) { r.CV.Personal.Phone = "1" })
	for name, c := range map[string]struct {
		resume, stdin   string
		reason, problem string
		err             string
	}{
		"the file changed":           {resume: valid + "# By hand.\n", stdin: phone, reason: "changed"},
		"the file changed and broke": {resume: broken, stdin: phone, reason: "changed"},
		"no address":                 {resume: valid, stdin: edit(func(r *cvReport) { r.CV.Personal.Email = "" }), reason: "invalid", problem: "personal.email must be a real address"},
		"two skills with one name":   {resume: valid, stdin: edit(func(r *cvReport) { r.CV.Skills[1].Name = "swift 6" }), reason: "invalid", problem: `skill "swift 6" is listed twice`},
		"not YAML":                   {resume: broken, stdin: `{"version": "` + config.MasterCVVersion([]byte(broken)) + `", "cv": {}}`, err: "yaml: line"},
		"not JSON":                   {resume: valid, stdin: `{"version"`, err: "stdin"},
		"no cv":                      {resume: valid, stdin: `{"version": "x"}`, err: `no "cv"`},
		"an unknown key":             {resume: valid, stdin: strings.Replace(phone, `"phone"`, `"fone"`, 1), err: `unknown field "fone"`},
		"a section left out":         {resume: valid, stdin: edit(func(r *cvReport) { r.CV.Awards = nil }), err: "awards is missing"},
	} {
		writeCV(t, c.resume)
		out, err := runCV(t, c.stdin, "save")
		var saved cvSaved
		switch {
		case c.err != "":
			if err == nil || !strings.Contains(err.Error(), c.err) || len(out) > 0 {
				t.Errorf("%s: %s, %v; want an error with %q", name, out, err, c.err)
			}
		case err != nil || json.Unmarshal(out, &saved) != nil:
			t.Errorf("%s: %v\n%s", name, err, out)
		case saved.Saved || saved.Reason != c.reason || !strings.Contains(strings.Join(saved.Problems, "\n"), c.problem) || !strings.Contains(string(out), `"problems": [`):
			t.Errorf("%s: %s", name, out)
		}
		if cvText(t, cvFile) != c.resume || fileExists("data/cv_history") {
			t.Errorf("%s: something was written", name)
		}
	}
	writeCV(t, broken)
	if out, err := runCV(t, "", "show"); err == nil || len(out) > 0 {
		t.Errorf("show of a file that is not YAML = %s, %v", out, err)
	}
}

func TestCVShowsAndFixesAResumeWithProblems(t *testing.T) {
	resume := cvProject(t)
	writeCV(t, strings.Replace(resume, "email: ana@souza.dev ", "email: ana at souza", 1))
	report := shownCV(t)
	if len(report.Problems) != 1 || !strings.Contains(report.Problems[0], "personal.email") || report.CV.Personal.Email != "ana at souza" {
		t.Fatalf("show = %q, %q", report.Problems, report.CV.Personal.Email)
	}
	report.CV.Personal.Email = "ana@souza.dev"
	if saved, err := sendCV(t, report); err != nil || !saved.Saved || len(shownCV(t).Problems) > 0 {
		t.Errorf("save = %+v, %v", saved, err)
	}
}

func TestCVSaveFollowsASymlink(t *testing.T) {
	resume := cvProject(t)
	elsewhere := filepath.Join(t.TempDir(), "resume.yaml")
	interrupted := filepath.Join(filepath.Dir(elsewhere), ".resume.yaml.1.tmp")
	if err := errors.Join(os.Rename(cvFile, elsewhere), os.Symlink(elsewhere, cvFile), os.WriteFile(interrupted, nil, 0o600)); err != nil {
		t.Fatal(err)
	}
	report := shownCV(t)
	report.CV.Personal.Phone = "+55 11 91111-1111"
	if saved, err := sendCV(t, report); err != nil || !saved.Saved {
		t.Fatalf("save = %+v, %v", saved, err)
	}
	if target, err := os.Readlink(cvFile); err != nil || target != elsewhere {
		t.Errorf("master_cv.yaml is not a link to %s any more: %q, %v", elsewhere, target, err)
	}
	if cvText(t, elsewhere) != strings.Replace(resume, oldPhone, newPhone, 1) {
		t.Error("the linked file does not have the edit")
	}
	if fileExists(interrupted) {
		t.Error("the draft of an interrupted save is still next to the linked file")
	}
}

func TestCVSaveKeepsTheFirstCopyAndTheLast19(t *testing.T) {
	cvProject(t)
	var contents []string
	for i := range 23 {
		contents = append(contents, cvText(t, cvFile))
		report := shownCV(t)
		report.CV.Personal.Phone = fmt.Sprint("+55 41 ", i)
		if saved, err := sendCV(t, report); err != nil || !saved.Saved {
			t.Fatalf("save %d = %+v, %v", i, saved, err)
		}
	}
	copies, _ := filepath.Glob("data/cv_history/*")
	if len(copies) != 20 {
		t.Fatalf("%d copies, want 20", len(copies))
	}
	for i, path := range copies {
		save := 3 + i
		if i == 0 {
			save = 0
		}
		if cvText(t, path) != contents[save] {
			t.Errorf("copy %d is not the resume before save %d", i, save)
		}
	}
}

func TestCVSaveSeesAnEditMadeMeanwhile(t *testing.T) {
	resume := cvProject(t)
	report := shownCV(t)
	report.CV.Personal.Phone = "+55 11 91111-1111"
	defer func() { renameFile = os.Rename }()
	renameFile = func(from, to string) error {
		writeCV(t, resume+"# By hand, during the save.\n")
		return os.Rename(from, to)
	}
	saved, err := sendCV(t, report)
	if err != nil || saved.Saved || saved.Reason != "changed" {
		t.Errorf("save = %+v, %v; want changed", saved, err)
	}
	if got := cvText(t, cvFile); got != resume+"# By hand, during the save.\n" {
		t.Errorf("the edit made by hand was lost:\n%s", got)
	}
	noCVDrafts(t)
}

func TestCVSaveInterruptedBeforeTheRename(t *testing.T) {
	const crashed = 42
	if dir := os.Getenv("KALICO_TEST_CV_CRASH"); dir != "" {
		t.Chdir(dir)
		renameFile = func(from, to string) error {
			if filepath.Base(to) == config.MasterCVFile {
				os.Exit(crashed)
			}
			return os.Rename(from, to)
		}
		report := shownCV(t)
		report.CV.Personal.Phone = "+55 11 91111-1111"
		sendCV(t, report)
		return
	}
	resume := cvProject(t)
	dir, err := os.Getwd()
	if err != nil {
		t.Fatal(err)
	}
	bin, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	child := exec.CommandContext(t.Context(), bin, "-test.run=^"+t.Name()+"$")
	child.Env = append(os.Environ(), "KALICO_TEST_CV_CRASH="+dir)
	out, err := child.CombinedOutput()
	if child.ProcessState.ExitCode() != crashed {
		t.Fatalf("the save was not interrupted: %v\n%s", err, out)
	}
	if cvText(t, cvFile) != resume {
		t.Error("the interrupted save changed the resume")
	}
	copies, _ := filepath.Glob("data/cv_history/master_cv-*.yaml")
	if len(copies) != 1 || cvText(t, copies[0]) != resume {
		t.Errorf("the copy made before the interruption is not whole: %v", copies)
	}
	report := shownCV(t)
	report.CV.Personal.Phone = "+55 11 91111-1111"
	if saved, err := sendCV(t, report); err != nil || !saved.Saved || cvText(t, cvFile) != strings.Replace(resume, oldPhone, newPhone, 1) {
		t.Errorf("the next save = %+v, %v", saved, err)
	}
	noCVDrafts(t)
}
