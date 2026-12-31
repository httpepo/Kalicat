package cli

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/httpepo/kalico/internal/app"
	"github.com/httpepo/kalico/internal/applicator"
	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/mail"
)

var errNotLoaded = errors.New("exit status 113")

func TestMain(m *testing.M) {
	launchctl = func(...string) (string, error) { return "", errNotLoaded }
	security = func(string) error { return errors.New("a test tried to write to the Keychain") }
	checkIMAP = func(*mail.Client, context.Context) error { return errors.New("a test tried to log in to a mailbox") }
	keyRefusal = func(context.Context, config.LLM, string) string { return "" }
	tools, err := os.MkdirTemp("", "kalico-tools-")
	if err == nil {
		err = os.WriteFile(filepath.Join(tools, "security"), []byte("#!/bin/sh\nexit 44\n"), 0o755)
	}
	if err != nil {
		panic(err)
	}
	os.Setenv("PATH", tools+":"+os.Getenv("PATH"))
	code := m.Run()
	os.RemoveAll(tools)
	os.Exit(code)
}

const programOfTheAgents = "/Applications/Kalico.app/Contents/Helpers/job-engine"

func launchctlSample(t *testing.T, state string) string {
	t.Helper()
	printed, err := os.ReadFile(filepath.Join(packageDir, "testdata", "launchctl-print-"+state+".txt"))
	if err != nil {
		t.Fatal(err)
	}
	return strings.TrimSpace(string(printed))
}

func fakeLaunchctl(t *testing.T, collect, apply string, applyLog ...string) {
	t.Helper()
	log := filepath.Join(t.TempDir(), "apply.log")
	writeFile(t, log, strings.Join(applyLog, "\n"), 0o600)
	oldLaunchctl, oldHasLaunchd, oldExecutable := launchctl, hasLaunchd, executable
	t.Cleanup(func() { launchctl, hasLaunchd, executable = oldLaunchctl, oldHasLaunchd, oldExecutable })
	hasLaunchd = true
	executable = func() (string, error) { return programOfTheAgents, nil }
	launchctl = func(args ...string) (string, error) {
		if len(args) != 2 || args[0] != "print" {
			t.Errorf("status ran launchctl %v, want only print", args)
		}
		state := map[string]string{guiDomain() + "/" + collectLabel: collect, guiDomain() + "/" + applyLabel: apply}[args[1]]
		printed := strings.ReplaceAll(launchctlSample(t, state), "/Users/ana/Library/Application Support/Kalico/data/logs/apply.log", log)
		if state == "off" {
			return printed, errNotLoaded
		}
		return printed, nil
	}
}

func TestLaunchAgentsReportEachState(t *testing.T) {
	const home = "/Users/ana/Library/Application Support/Kalico"
	configError := []string{"apply daemon started (max 20/day, every 20–40 min); Ctrl+C to stop",
		"Error: qa_memory.yaml: answers[0] has no patterns", app.OnboardHint, "", ""}
	for _, c := range []struct {
		name  string
		apply string
		log   []string
		want  statusAgent
	}{
		{"off", "off", nil, statusAgent{Name: "apply", State: agentOff}},
		{"running", "running", configError, statusAgent{Name: "apply", State: agentRunning, Home: home}},
		{"failed", "failed", configError,
			statusAgent{Name: "apply", State: agentFailed, Home: home, Error: "Error: qa_memory.yaml: answers[0] has no patterns"}},
		{"failed with a log time", "failed", []string{`time=2026-12-13T15:00:00.000-03:00 level=INFO msg="daily cap reached" submitted=20`},
			statusAgent{Name: "apply", State: agentFailed, Home: home, Error: `level=INFO msg="daily cap reached" submitted=20`}},
		{"failed with a long line", "failed", []string{strings.Repeat("é", 400)},
			statusAgent{Name: "apply", State: agentFailed, Home: home, Error: strings.Repeat("é", 299) + "…"}},
		{"failed without a log", "failed", nil, statusAgent{Name: "apply", State: agentFailed, Home: home}},
		{"daemon restarting", "failed", []string{"Error: " + applicator.ErrRestart.Error(), ""},
			statusAgent{Name: "apply", State: agentRestarting, Home: home}},
		{"cycle restarting", "failed", []string{"Error: " + errRestart.Error()},
			statusAgent{Name: "apply", State: agentRestarting, Home: home}},
	} {
		t.Run(c.name, func(t *testing.T) {
			fakeLaunchctl(t, "running", c.apply, c.log...)
			got := launchAgents()
			if len(got) != 2 || got[0] != (statusAgent{Name: "collect", State: agentRunning, Home: home}) || got[1] != c.want {
				t.Errorf("agents = %+v, want collect running and %+v", got, c.want)
			}
		})
	}
}

func TestAnAgentThatNeverExitedIsRestarting(t *testing.T) {
	waiting := strings.Replace(launchctlSample(t, "running"), "\tstate = running\n", "\tstate = spawn scheduled\n", 1)
	ours := func(string) bool { return true }
	got := parseAgent("collect", waiting, ours, func(string) string { return "Error: from an older run" })
	if got.State != agentRestarting || got.Error != "" {
		t.Errorf("agent = %+v, want it restarting without an error", got)
	}
}

func TestAgentsOfAnotherProgramAreNamed(t *testing.T) {
	fakeLaunchctl(t, "running", "failed")
	executable = func() (string, error) { return "/Applications/Kalicat.app/Contents/Helpers/job-engine", nil }
	for _, a := range launchAgents() {
		if a.OtherProgram != programOfTheAgents {
			t.Errorf("%s: other program = %q, want %q", a.Name, a.OtherProgram, programOfTheAgents)
		}
	}
}

func TestALinkToTheSameProgramIsTheSameProgram(t *testing.T) {
	folder := t.TempDir()
	program, link := filepath.Join(folder, "job-engine"), filepath.Join(folder, "link")
	writeFile(t, program, "", 0o755)
	if err := os.Symlink(program, link); err != nil {
		t.Fatal(err)
	}
	old := executable
	defer func() { executable = old }()
	for this, agent := range map[string]string{program: link, link: program} {
		executable = func() (string, error) { return this, nil }
		if !isThisProgram(agent) {
			t.Errorf("%s runs %s, want the same program", this, agent)
		}
	}
	if isThisProgram(filepath.Join(folder, "deleted")) {
		t.Error("a program that is gone counts as this one")
	}
}

func TestNoAgentsWithoutLaunchd(t *testing.T) {
	old := hasLaunchd
	defer func() { hasLaunchd = old }()
	hasLaunchd = false
	if got := launchAgents(); got == nil || len(got) != 0 {
		t.Errorf("agents = %#v, want an empty list", got)
	}
}

func TestAgentsOfTheAppAreShownAsKalico(t *testing.T) {
	old := executable
	defer func() { executable = old }()
	const key = "<key>AssociatedBundleIdentifiers</key>\n\t<string>com.jobengine.kalico</string>"
	for bin, want := range map[string]int{
		"/Applications/Kalico.app/Contents/Helpers/job-engine": 2,
		"/Users/ana/kalico/bin/job-engine":                     0,
	} {
		executable = func() (string, error) { return bin, nil }
		out, err := run(t, t.TempDir(), "launchd", "print")
		if err != nil {
			t.Fatal(err)
		}
		if got := strings.Count(out, key); got != want || strings.Count(out, "AssociatedBundleIdentifiers") != want {
			t.Errorf("%s: %d agents name the app, want %d:\n%s", bin, got, want, out)
		}
	}
}
