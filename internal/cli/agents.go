package cli

import (
	"io"
	"os"
	"regexp"
	"runtime"
	"slices"
	"strings"

	"github.com/httpepo/kalico/internal/app"
	"github.com/httpepo/kalico/internal/applicator"
	"github.com/httpepo/kalico/internal/textutil"
)

type agentState string

const (
	agentOff        agentState = "off"
	agentRunning    agentState = "running"
	agentRestarting agentState = "restarting"
	agentFailed     agentState = "failed"
)

type statusAgent struct {
	Name         string     `json:"name"`
	State        agentState `json:"state"`
	Home         string     `json:"home,omitempty"`
	OtherProgram string     `json:"other_program,omitempty"`
	Error        string     `json:"error,omitempty"`
}

var hasLaunchd = runtime.GOOS == "darwin"

func launchAgents() []statusAgent {
	agents := []statusAgent{}
	if !hasLaunchd {
		return agents
	}
	for _, a := range []struct{ name, label string }{{"collect", collectLabel}, {"apply", applyLabel}} {
		printed, err := launchctl("print", guiDomain()+"/"+a.label)
		if err != nil {
			agents = append(agents, statusAgent{Name: a.name, State: agentOff})
			continue
		}
		agents = append(agents, parseAgent(a.name, printed, isThisProgram, lastLogLine))
	}
	return agents
}

func isThisProgram(path string) bool {
	this, err := thisProgram()
	return err != nil || this == resolved(path)
}

func parseAgent(name, printed string, isOurs func(program string) bool, lastLine func(log string) string) statusAgent {
	service := map[string]string{}
	for line := range strings.Lines(printed) {
		key, value, found := strings.Cut(strings.TrimSpace(line), " = ")
		if found && strings.HasPrefix(line, "\t") && !strings.HasPrefix(line, "\t\t") {
			service[key] = value
		}
	}
	a := statusAgent{Name: name, State: agentRunning, Home: service["working directory"]}
	if program := service["program"]; program != "" && !isOurs(program) {
		a.OtherProgram = program
	}
	if service["state"] == "running" {
		return a
	}
	last := lastLine(service["stdout path"])
	exit, exited := service["last exit code"]
	exited = exited && exit != "(never exited)"
	restarts := strings.Contains(last, errRestart.Error()) || strings.Contains(last, applicator.ErrRestart.Error())
	if !exited || restarts {
		a.State = agentRestarting
		return a
	}
	a.State, a.Error = agentFailed, textutil.Truncate(logTime.ReplaceAllString(last, ""), maxAgentError-1)
	return a
}

const maxAgentError = 300

var logTime = regexp.MustCompile(`^time=\S+ `)

const logTail = 64 << 10

func lastLogLine(path string) string {
	f, err := os.Open(path)
	if err != nil {
		return ""
	}
	defer f.Close()
	if info, err := f.Stat(); err == nil && info.Size() > logTail {
		f.Seek(-logTail, io.SeekEnd)
	}
	tail, _ := io.ReadAll(io.LimitReader(f, logTail))
	for _, line := range slices.Backward(strings.Split(string(tail), "\n")) {
		if line = strings.TrimSpace(line); line != "" && line != app.OnboardHint {
			return line
		}
	}
	return ""
}
