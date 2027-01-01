package cli

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log/slog"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/spf13/cobra"

	"github.com/httpepo/kalico/internal/app"
	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/db"
	"github.com/httpepo/kalico/internal/job"
)

var statusNow = time.Date(2026, 12, 13, 18, 0, 0, 0, time.UTC)

func statusFixture(t *testing.T) *app.App {
	t.Helper()
	dir := t.TempDir()
	writeFile(t, filepath.Join(dir, "config", "profile_rules.yaml"), `freshness:
  same_day_only: true
  ideal_max_age_hours: 4
  timezone: "America/Sao_Paulo"
workplace_rules:
  remote:
    allowed_regions: [{region: "Worldwide"}]
stack_rules:
  must_have_any: ["iOS", "Mobile"]
ignored_gaps: ["WebSockets"]
`, 0o600)
	writeFile(t, filepath.Join(dir, "config", "master_cv.yaml"), `personal:
  name: "Ana Souza"
  email: "ana@souza.test"
skills:
  - name: "Swift"
  - name: "XCTest"
`, 0o600)
	t.Chdir(dir)
	ctx := t.Context()
	a, err := app.Open(ctx, "config", config.Needs{}, slog.New(slog.NewTextHandler(io.Discard, nil)))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { a.Close() })
	a.Store.Now = func() time.Time { return statusNow }

	ago := func(d time.Duration) time.Time { return statusNow.Add(-d) }
	exec := func(query string, args ...any) {
		t.Helper()
		if _, err := a.Store.SQL().ExecContext(ctx, query, args...); err != nil {
			t.Fatalf("%s: %v", query, err)
		}
	}
	add := func(st job.Status, company, title string, updated time.Duration, change func(*job.Job)) int64 {
		t.Helper()
		j := &job.Job{Posting: job.Posting{Source: "lever", ExternalID: company, Company: company, Title: title, Workplace: job.Remote,
			URL: "https://jobs.example.com/" + job.CompanyKey(company), PublishedAt: ago(30 * time.Hour)}, Language: "en", Status: st}
		if change != nil {
			change(j)
		}
		if err := a.Store.InsertJob(ctx, j); err != nil {
			t.Fatal(err)
		}
		exec(`UPDATE jobs SET updated_at = ? WHERE id = ?`, ago(updated).Unix(), j.ID)
		return j.ID
	}
	add(job.StatusQueued, "Acme", "Senior iOS Engineer", time.Hour, func(j *job.Job) {
		j.PublishedAt, j.Score, j.Region, j.ApplyURL = ago(2*time.Hour), 0.8123, "EU", "https://jobs.lever.co/acme/1"
	})
	add(job.StatusQueued, "Beta", "iOS Engineer", time.Hour, func(j *job.Job) { j.Score, j.Region = 0.91, "US" })
	add(job.StatusQueued, "Gamma", "Staff Mobile Engineer", time.Hour, func(j *job.Job) {
		j.PublishedAt, j.FirstSeenAt, j.Score, j.Region = time.Time{}, ago(50*time.Hour), 0.7, "LATAM"
	})
	add(job.StatusReviewGeo, "Delta", "Senior iOS Developer", 90*time.Minute, func(j *job.Job) {
		j.Reason = "location: hybrid in Lisbon, relocation not stated"
	})
	add(job.StatusGapPartial, "Epsilon", "Mobile Engineer (React Native)", 48*time.Hour, func(j *job.Job) {
		j.Reason, j.ApplyURL = "gap: React Native 2 years < 4", "https://jobs.ashbyhq.com/epsilon/2"
		j.AuditCategory, j.AuditJSON = "GAP_PARCIAL", `{"category": "GAP_PARCIAL", "missing_requirements": ["Fastlane", "GraphQL"]}`
	})
	omicron := add(job.StatusFailed, "Omicron", "Senior Android Engineer - AI Product", 6*time.Hour, func(j *job.Job) {
		j.Reason = "resume: open data/resumes/Omicron.pdf: no such file or directory"
	})
	zeta := add(job.StatusFailed, "Zeta", "Senior iOS Engineer", 5*time.Hour, func(j *job.Job) {
		j.Reason, j.ResumePath = "unconfirmed after submit: no confirmation after submit", "data/resumes/Zeta_Senior_iOS_Engineer.pdf"
	})
	eta := add(job.StatusSubmitted, "Eta", "iOS Engineer", 3*time.Hour, func(j *job.Job) {
		j.ResumePath = "data/resumes/Eta_iOS_Engineer.pdf"
	})
	theta := add(job.StatusConfirmed, "Theta", "Senior iOS Engineer", 4*time.Hour, func(j *job.Job) {
		j.ResumePath = "data/resumes/Theta_Senior_iOS_Engineer.pdf"
	})
	iota := add(job.StatusSubmitted, "Iota", "Mobile Developer", time.Hour, nil)
	add(job.StatusRejected, "Kappa", "iOS Platform Engineer", 72*time.Hour, func(j *job.Job) {
		j.Reason = "coverage 60% < 75% (missing Fastlane, GraphQL); tversky 0.49"
	})
	add(job.StatusSkippedRules, "Lambda", "Backend Engineer", 72*time.Hour, nil)
	add(job.StatusRejected, "Sigma", "iOS Engineer, Realtime", 96*time.Hour, func(j *job.Job) {
		j.Reason = "coverage 50% < 75% (missing GraphQL, WebSockets); tversky 0.41"
	})

	for _, name := range []string{
		fmt.Sprintf("failed-job%d-20261212-101500.png", zeta), fmt.Sprintf("failed-job%d-20261213-091000.png", zeta),
		fmt.Sprintf("dryrun-job%d-20261211-080000.png", zeta), fmt.Sprintf("failed-job%d0-20261213-120000.png", zeta),
	} {
		writeFile(t, filepath.Join("data", "logs", name), "png", 0o600)
	}
	exec(`UPDATE jobs SET requeues = 2 WHERE id = ?`, omicron)
	exec(`UPDATE jobs SET requeues = 1 WHERE id = ?`, zeta)
	application := func(jobID int64, channel string, st job.Status, detail string, started time.Duration) {
		exec(`INSERT INTO applications (job_id, channel, status, detail, company_key, started_at, finished_at)
			SELECT id, ?, ?, ?, company_key, ?, ? FROM jobs WHERE id = ?`,
			channel, string(st), detail, ago(started).Unix(), ago(started-time.Minute).Unix(), jobID)
	}
	application(theta, "lever", job.StatusConfirmed, "confirmed on page: thank you for applying", 26*time.Hour)
	exec(`UPDATE applications SET confirmed_at = ? WHERE job_id = ?`, ago(3*time.Hour+58*time.Minute).Unix(), theta)
	application(zeta, "lever", job.StatusFailed, "unconfirmed after submit: no confirmation after submit", 5*time.Hour)
	application(eta, "greenhouse", job.StatusSubmitted, "confirmed on page: application received", 3*time.Hour)
	application(iota, job.ChannelManual, job.StatusSubmitted, markedByHand, time.Hour)
	reply := func(jobID int64, kind job.ReplyKind, subject string, received time.Duration) {
		exec(`INSERT INTO replies (message_id, application_id, kind, subject, sender, received_at)
			SELECT ?, id, ?, ?, 'People <people@example.com>', ? FROM applications WHERE job_id = ?`,
			subject, string(kind), subject, ago(received).Unix(), jobID)
	}
	reply(theta, job.ReplyInterview, "Can we talk on Thursday?", 100*time.Minute)
	reply(eta, job.ReplyRejection, "Your application to Eta", 150*time.Minute)
	reply(iota, job.ReplyOther, "Thank you for applying", 50*time.Minute)

	exec(`INSERT INTO source_runs (source, started_at, finished_at, fetched, inserted, error) VALUES
		('himalayas', ?, ?, 0, 0, 'HTTP 429 Too Many Requests'), ('greenhouse', ?, ?, 120, 3, ''), ('ashby', ?, ?, 80, 6, '')`,
		ago(3*time.Hour).Unix(), ago(3*time.Hour).Unix(), ago(20*time.Minute).Unix(), ago(15*time.Minute).Unix(),
		ago(19*time.Minute).Unix(), ago(14*time.Minute).Unix())
	exec(`INSERT INTO adapter_state (adapter, consecutive_failures, paused, paused_at, last_error, updated_at) VALUES
		('ashby', 1, 0, NULL, 'ashby: submit button not found', ?), ('greenhouse', 0, 0, NULL, '', ?),
		('lever', 3, 1, ?, 'lever: no confirmation after submit', ?)`,
		ago(time.Hour).Unix(), ago(time.Hour).Unix(), ago(2*time.Hour).Unix(), ago(2*time.Hour).Unix())
	exec(`INSERT INTO companies (ats, slug, origin, added_at) VALUES
		('greenhouse', 'acme', 'config', 1), ('greenhouse', 'eta', 'config', 1), ('lever', 'zeta', 'commoncrawl', 1)`)
	exec(`INSERT INTO us_visa_sponsors (company_key, name_norm, name, fiscal_year, approvals, denials) VALUES
		('acme', 'acme', 'Acme Inc', 2025, 12, 1), ('beta', 'beta', 'Beta LLC', 2025, 3, 0)`)
	return a
}

func runStatus(t *testing.T, a *app.App, o statusOptions) []byte {
	t.Helper()
	cmd := &cobra.Command{}
	var out bytes.Buffer
	cmd.SetOut(&out)
	cmd.SetContext(t.Context())
	if err := printStatus(cmd, a, o); err != nil {
		t.Fatal(err)
	}
	return out.Bytes()
}

func TestStatusText(t *testing.T) {
	golden(t, "status.golden.txt", runStatus(t, statusFixture(t), statusOptions{limit: 2, review: true}))
}

func TestStatusJSON(t *testing.T) {
	a := statusFixture(t)
	fakeLaunchctl(t, "running", "failed", "Error: qa_memory.yaml: answers[0] has no patterns", app.OnboardHint)
	executable = func() (string, error) { return "/Applications/Kalicat.app/Contents/Helpers/job-engine", nil }
	started := statusNow.Add(-20 * time.Minute)
	saveCycleAndNext(t, a, db.Cycle{StartedAt: started, FinishedAt: started.Add(6 * time.Minute), NextAt: started.Add(time.Hour)},
		statusNow.Add(20*time.Minute))
	golden(t, "status.golden.json", runStatus(t, a, statusOptions{limit: 10, json: true}))
}

func saveCycleAndNext(t *testing.T, a *app.App, c db.Cycle, next time.Time) {
	t.Helper()
	if err := errors.Join(a.Store.SaveCycle(t.Context(), c), a.Store.SetNextApplication(t.Context(), next)); err != nil {
		t.Fatal(err)
	}
}

func statusFields(t *testing.T, out []byte) map[string]any {
	t.Helper()
	var fields map[string]any
	if err := json.Unmarshal(out, &fields); err != nil {
		t.Fatalf("stdout is not one JSON object: %v\n%s", err, out)
	}
	return fields
}

func TestStatusJSONOnEmptyDatabase(t *testing.T) {
	out, err := run(t, t.TempDir(), "status", "--json", "--reset-breakers")
	if err != nil {
		t.Fatal(err)
	}
	fields := statusFields(t, []byte(out))
	for _, key := range []string{"agents", "counts", "queue", "review", "failed", "applications", "sources", "breakers",
		"missing_skills", "activity", "replies"} {
		if list, ok := fields[key].([]any); !ok || (key != "agents" && len(list) != 0) {
			t.Errorf("%s = %#v, want an empty list", key, fields[key])
		}
	}
	for _, key := range []string{"cycle", "paused_since", "next_application_at"} {
		if value, ok := fields[key]; !ok || value != nil {
			t.Errorf("%s = %#v, want null", key, value)
		}
	}
	if boards, ok := fields["boards"].(map[string]any); !ok || len(boards) != 0 {
		t.Errorf("boards = %#v, want an empty object", fields["boards"])
	}
}

func TestStatusShowsARunningCycleWithoutAnEnd(t *testing.T) {
	a := statusFixture(t)
	saveCycleAndNext(t, a, db.Cycle{StartedAt: statusNow.Add(-time.Minute)}, statusNow)
	got := statusFields(t, runStatus(t, a, statusOptions{json: true}))["cycle"]
	want := map[string]any{"started_at": "2026-12-13T14:59:00-03:00", "error": ""}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("cycle = %v, want %v", got, want)
	}
}

func TestStatusTellsTheDayWithoutTheApplicationsMadeByHand(t *testing.T) {
	a := statusFixture(t)
	if _, err := a.Store.SQL().Exec(`INSERT INTO source_runs (source, started_at) VALUES ('ashby', ?)`,
		statusNow.Add(-16*time.Hour).Unix()); err != nil {
		t.Fatal(err)
	}
	got := statusFields(t, runStatus(t, a, statusOptions{json: true}))["day"]
	want := map[string]any{
		"starts_at": "2026-12-13T00:00:00-03:00",
		"applications": []any{
			map[string]any{"at": "2026-12-13T12:00:00-03:00", "company": "Eta", "title": "iOS Engineer"},
		},
		"searches": []any{
			map[string]any{"at": "2026-12-13T12:00:00-03:00", "new_jobs": 0.0},
			map[string]any{"at": "2026-12-13T14:40:00-03:00", "new_jobs": 9.0},
		},
	}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("day = %v, want %v", got, want)
	}
}

func TestStatusShowsTheNextApplicationOnlyWhenOneIsComing(t *testing.T) {
	a := statusFixture(t)
	next := func(at time.Time) any {
		t.Helper()
		saveCycleAndNext(t, a, db.Cycle{StartedAt: statusNow}, at)
		return statusFields(t, runStatus(t, a, statusOptions{json: true}))["next_application_at"]
	}
	soon := statusNow.Add(20 * time.Minute)
	if got := next(soon); got != "2026-12-13T15:20:00-03:00" {
		t.Errorf("with a queue = %v, want 15:20", got)
	}
	if got := next(statusNow.Add(-time.Second)); got != nil {
		t.Errorf("in the past = %v, want null", got)
	}
	if err := a.Store.PauseApplying(t.Context()); err != nil {
		t.Fatal(err)
	}
	if got := next(soon); got != nil {
		t.Errorf("while paused = %v, want null", got)
	}
	if err := a.Store.ResumeApplying(t.Context()); err != nil {
		t.Fatal(err)
	}
	if _, err := a.Store.SQL().Exec(`UPDATE jobs SET status = 'SKIPPED_CLOSED' WHERE status = 'QUEUED'`); err != nil {
		t.Fatal(err)
	}
	if got := next(soon); got != nil {
		t.Errorf("with an empty queue = %v, want null", got)
	}
}

func TestStatusWorksWithoutAResumeOrRules(t *testing.T) {
	for _, broken := range []string{"master_cv.yaml", "profile_rules.yaml"} {
		a := statusFixture(t)
		writeFile(t, filepath.Join("config", broken), "made_up_key: 1\n", 0o600)
		fields := statusFields(t, runStatus(t, a, statusOptions{json: true}))
		if skills, ok := fields["missing_skills"].([]any); !ok || len(skills) != 0 {
			t.Errorf("missing_skills without %s = %v, want an empty list", broken, fields["missing_skills"])
		}
	}
}

func TestActivityNamesTheJobEvenWithoutACompany(t *testing.T) {
	a := statusFixture(t)
	if _, err := a.Store.SQL().Exec(`UPDATE jobs SET company = '' WHERE company = 'Iota'`); err != nil {
		t.Fatal(err)
	}
	activity := statusFields(t, runStatus(t, a, statusOptions{json: true}))["activity"].([]any)
	want := []any{
		map[string]any{"at": "2026-12-13T14:41:00-03:00", "kind": "new_jobs", "count": 9.0, "sources": []any{"ashby", "greenhouse"}},
		map[string]any{"at": "2026-12-13T14:01:00-03:00", "kind": "submitted", "job_id": 10.0, "company": "", "title": "Mobile Developer"},
	}
	if !reflect.DeepEqual(activity[:2], want) {
		t.Errorf("activity = %v, want %v", activity[:2], want)
	}
}

func TestPauseAndResumeShowInStatus(t *testing.T) {
	dir := t.TempDir()
	for _, step := range []struct {
		command string
		paused  bool
	}{{"pause", true}, {"pause", true}, {"resume", false}, {"resume", false}} {
		if _, err := run(t, dir, step.command); err != nil {
			t.Fatalf("%s: %v", step.command, err)
		}
		text, err := run(t, dir, "status")
		if err != nil {
			t.Fatal(err)
		}
		out, err := run(t, dir, "status", "--json")
		if err != nil {
			t.Fatal(err)
		}
		since := statusFields(t, []byte(out))["paused_since"]
		if strings.Contains(text, "\nApplying PAUSED since ") != step.paused || (since != nil) != step.paused {
			t.Errorf("after %s: paused_since %v, text:\n%s", step.command, since, text)
		}
	}
}
