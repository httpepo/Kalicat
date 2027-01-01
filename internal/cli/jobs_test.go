package cli

import (
	"bytes"
	"encoding/json"
	"fmt"
	"go/ast"
	"go/parser"
	"go/token"
	"io"
	"log/slog"
	"path/filepath"
	"reflect"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/spf13/cobra"

	"github.com/httpepo/kalico/internal/app"
	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/db"
	"github.com/httpepo/kalico/internal/job"
)

func declaredStatuses(t *testing.T) []job.Status {
	t.Helper()
	files, err := filepath.Glob(filepath.Join(packageDir, "..", "job", "*.go"))
	if err != nil {
		t.Fatal(err)
	}
	var out []job.Status
	for _, path := range files {
		if strings.HasSuffix(path, "_test.go") {
			continue
		}
		file, err := parser.ParseFile(token.NewFileSet(), path, nil, 0)
		if err != nil {
			t.Fatal(err)
		}
		ast.Inspect(file, func(n ast.Node) bool {
			spec, ok := n.(*ast.ValueSpec)
			if !ok || !strings.HasPrefix(spec.Names[0].Name, "Status") {
				return true
			}
			var value string
			if len(spec.Values) == 1 {
				if literal, ok := spec.Values[0].(*ast.BasicLit); ok {
					value, _ = strconv.Unquote(literal.Value)
				}
			}
			if value == "" {
				t.Fatalf("cannot read the value of %s", spec.Names[0].Name)
			}
			out = append(out, job.Status(value))
			return true
		})
	}
	if !slices.Contains(out, job.StatusFailed) {
		t.Fatalf("statuses declared in internal/job = %v", out)
	}
	return out
}

func jobsFixture(t *testing.T) *app.App {
	t.Helper()
	t.Chdir(t.TempDir())
	writeFile(t, "config/profile_rules.yaml", `freshness:
  same_day_only: true
  timezone: "America/Sao_Paulo"
stack_rules:
  must_have_any: ["Swift"]
`, 0o600)
	a, err := app.Open(t.Context(), "config", config.Needs{}, slog.New(slog.NewTextHandler(io.Discard, nil)))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { a.Close() })
	a.Store.Now = func() time.Time { return statusNow }

	const day = 24 * time.Hour
	add := func(st job.Status, posted, seen time.Duration, company, title, location, source, reason string, change func(*job.Job)) {
		t.Helper()
		j := &job.Job{Posting: job.Posting{Source: source, ExternalID: company, Company: company, Title: title, Location: location,
			URL: "https://jobs.example.com/" + job.CompanyKey(company), PublishedAt: statusNow.Add(-posted),
			Description: "never listed"}, FirstSeenAt: statusNow.Add(-seen), Status: st, Reason: reason}
		if change != nil {
			change(j)
		}
		if err := a.Store.InsertJob(t.Context(), j); err != nil {
			t.Fatal(err)
		}
	}
	add(job.StatusNew, time.Hour, 20*time.Minute, "Meridian Rail", "Senior iOS Engineer", "Remote, Europe", "greenhouse", "", nil)
	add(job.StatusQueued, 3*time.Hour, 2*time.Hour, "Papaya Travel", "iOS Engineer, Growth", "Remote", "ashby",
		"meets essentially all must-haves", func(j *job.Job) { j.ApplyURL = "https://jobs.ashbyhq.com/papaya/2" })
	add(job.StatusReviewGeo, 7*time.Hour, 6*time.Hour, "Vela Robotics", "iOS Engineer", "Berlin", "greenhouse",
		"the posting asks for work authorization in Germany", nil)
	add(job.StatusFailed, 8*time.Hour, 8*time.Hour, "Kite Freight", "iOS Engineer", "Remote, US", "greenhouse",
		`fill "School": no option matches`, nil)
	add(job.StatusRejected, 10*time.Hour, 9*time.Hour, "Atlas Grocery", "Mobile Engineer", "Remote", "greenhouse",
		"coverage 58% < 75% (missing Kotlin, GraphQL); tversky 0.52", nil)
	add(job.StatusGapPartial, 11*time.Hour, 10*time.Hour, "Cedar Bank", "Senior Mobile Engineer", "Remote, Portugal", "lever",
		"one must-have missing: GraphQL", nil)
	add(job.StatusSkippedTextareas, 12*time.Hour, 11*time.Hour, "Tern Weather", "iOS Engineer", "Remote", "ashby",
		"3 required free-text questions (max 2)", nil)
	add(job.StatusSkippedLowConfidence, 13*time.Hour, 12*time.Hour, "Harbor Lane", "iOS Developer", "", "lever",
		`"Notice period" answered with confidence 0.55 (< 0.80)`, nil)
	add(job.StatusSkippedDomain, 14*time.Hour, 13*time.Hour, "Opal Dental", "iOS Developer", "Remote, LATAM", "himalayas",
		"no automatic application channel: domain outside the whitelist (https://jobs.example.com/opaldental)", nil)
	add(job.StatusSkippedLogin, 15*time.Hour, 14*time.Hour, "Basil Kitchens", "iOS Engineer", "Lisbon", "workable",
		"the form asks for a password (account wall)", nil)
	add(job.StatusSkippedMedia, 16*time.Hour, 15*time.Hour, "Drift Cinema", "Senior iOS Engineer", "Remote", "lever",
		"requires video introduction", nil)
	add(job.StatusSkippedFormat, 17*time.Hour, 16*time.Hour, "Paper Crane", "iOS Engineer, Tools", "Remote", "teamtailor",
		`required file upload "Portfolio": only the resume is uploaded automatically`, nil)
	add(job.StatusSkippedRules, 19*time.Hour, 18*time.Hour, "Pebble Legal", "iOS Engineer", "Austin", "greenhouse",
		"on-site in Austin: city not allowed", func(j *job.Job) { j.AuditCategory = "ALTA_ADERENCIA" })
	add(job.StatusSkippedCaptcha, 20*time.Hour, 19*time.Hour, "Juniper Fit", "Senior iOS Engineer", "Remote", "lever",
		"after submit: hCaptcha", nil)
	add(job.StatusFailed, 22*time.Hour, 21*time.Hour, "Marble Games", "iOS Engineer, Tools", "Remote", "ashby",
		"unconfirmed after submit: no confirmation after submit", nil)
	add(job.StatusSkippedCooldown, 0, 2*day, "Norte Pagamentos", "iOS Engineer, Checkout", "Remote, Brazil", "lever",
		"applied to Norte Pagamentos on 2026-11-20 (cooldown 120 days)", func(j *job.Job) { j.DateOnly = true })
	add(job.StatusSkippedClosed, 40*day, 29*day, "Quill & Co", "Mobile Engineer (iOS)", "Lisbon", "hackernews",
		"no longer accepting applications", func(j *job.Job) { j.URL, j.ApplyEmail = "", "jobs@quill.example" })
	add(job.StatusReviewGeo, 45*day, 44*day, "Tidewater Maps", "iOS Engineer, Offline", "Dublin", "ashby",
		"geographic concern", nil)

	add(job.StatusRejected, time.Hour, 31*day, "Granite Security", "iOS Security Engineer", "Remote, US", "ashby",
		"negative gate: React Native", nil)
	for _, st := range leftOut {
		add(st, time.Hour, time.Hour, "Left out "+string(st), "iOS Engineer", "Remote", "lever", "", nil)
	}
	return a
}

var leftOut = []job.Status{job.StatusSubmitted, job.StatusConfirmed, job.StatusDuplicate}

func listJobs(t *testing.T, dir string, args ...string) jobsReport {
	t.Helper()
	out, err := run(t, dir, append([]string{"jobs", "--json"}, args...)...)
	if err != nil {
		t.Fatal(err)
	}
	var r jobsReport
	if err := json.Unmarshal([]byte(out), &r); err != nil {
		t.Fatalf("stdout is not one JSON object: %v\n%s", err, out)
	}
	return r
}

func TestJobsText(t *testing.T) {
	r, err := buildJobs(t.Context(), jobsFixture(t), 30)
	if err != nil {
		t.Fatal(err)
	}
	var out bytes.Buffer
	writeJobsText(&out, r)
	golden(t, "jobs.golden.txt", out.Bytes())
}

func TestJobsJSON(t *testing.T) {
	r, err := buildJobs(t.Context(), jobsFixture(t), 30)
	if err != nil {
		t.Fatal(err)
	}
	cmd := &cobra.Command{}
	var out bytes.Buffer
	cmd.SetOut(&out)
	if err := printJSON(cmd, r); err != nil {
		t.Fatal(err)
	}
	golden(t, "jobs.golden.json", out.Bytes())
}

func TestJobsListsOrLeavesOutEveryStatus(t *testing.T) {
	r, err := buildJobs(t.Context(), jobsFixture(t), 30)
	if err != nil {
		t.Fatal(err)
	}
	groups := map[job.Status]jobGroup{}
	for _, j := range r.Jobs {
		groups[j.Status] = j.Group
	}
	for _, st := range declaredStatuses(t) {
		group, listed := groups[st]
		if listed == slices.Contains(leftOut, st) || listed && group == "" {
			t.Errorf("%s: listed %v in group %q; give it a group in jobGroups and a job in jobsFixture, or leave it out", st, listed, group)
		}
	}
}

func TestJobsListsWhatStatusListsAtAnyAge(t *testing.T) {
	a := jobsFixture(t)
	if _, err := a.Store.SQL().Exec(`UPDATE jobs SET first_seen_at = 1, published_at = 1`); err != nil {
		t.Fatal(err)
	}
	r, err := buildJobs(t.Context(), a, 30)
	if err != nil {
		t.Fatal(err)
	}
	status, err := buildStatus(t.Context(), a, 10)
	if err != nil {
		t.Fatal(err)
	}
	var want []int64
	for _, j := range slices.Concat(status.Queue, status.Review, mapped(status.Failed, func(f failedJob) statusJob { return f.statusJob })) {
		want = append(want, j.ID)
	}
	got := mapped(r.Jobs, func(j unsentJob) int64 { return j.ID })
	slices.Sort(got)
	slices.Sort(want)
	if len(want) != 6 || !slices.Equal(got, want) {
		t.Errorf("jobs older than --days = %v, want the ones status lists: %v", got, want)
	}
}

func TestJobsOffersWhatRequeueAndMarkAppliedAccept(t *testing.T) {
	dir := t.TempDir()
	for name, content := range map[string]string{
		"config/profile_rules.yaml": `freshness:
  same_day_only: true
workplace_rules:
  remote:
    allowed_regions:
      - region: "Europe"
        allowed_languages: ["en"]
stack_rules:
  must_have_any: ["Swift"]
`,
		"config/master_cv.yaml": `personal:
  name: "Ana Souza"
  email: "ana@souza.test"
skills:
  - name: "Swift"
`,
		"config/engine.yaml": `llm:
  base_url: "http://127.0.0.1:9"
`,
		"data/resumes/Acme.pdf": "%PDF-1.7 test",
	} {
		writeFile(t, filepath.Join(dir, name), content, 0o600)
	}
	store, err := db.Open(t.Context(), filepath.Join(dir, "data", "jobs.db"))
	if err != nil {
		t.Fatal(err)
	}
	add := func(st job.Status, use string) int64 {
		t.Helper()
		j := &job.Job{Posting: job.Posting{Source: "lever", ExternalID: string(st) + use, Company: "Acme", Title: "Senior Swift Engineer",
			Location: "Remote - Europe", Workplace: job.Remote, ApplyURL: "https://jobs.lever.co/acme/1", PublishedAt: time.Now(),
			Description: "We are looking for a senior Swift engineer to join our team and build great products."},
			Status: st, ResumePath: "data/resumes/Acme.pdf"}
		if err := store.InsertJob(t.Context(), j); err != nil {
			t.Fatal(err)
		}
		return j.ID
	}
	type pair struct{ requeue, markApplied int64 }
	ids := map[job.Status]pair{}
	for _, st := range declaredStatuses(t) {
		ids[st] = pair{add(st, "requeue"), add(st, "mark-applied")}
	}
	store.Close()

	offered := map[int64][]jobAction{}
	for _, j := range listJobs(t, dir).Jobs {
		offered[j.ID] = j.Actions
	}
	accepts := func(command string, id int64) bool {
		_, err := run(t, dir, command, fmt.Sprint(id))
		return err == nil
	}
	for st, id := range ids {
		requeued, marked := accepts("requeue", id.requeue), accepts("mark-applied", id.markApplied)
		if slices.Contains(leftOut, st) {
			if requeued {
				t.Errorf("requeue takes a %s job, which jobs does not list", st)
			}
			continue
		}
		var want []jobAction
		if requeued {
			want = append(want, actionRequeue)
		}
		if marked {
			want = append(want, actionMarkApplied)
		}
		if got := offered[id.requeue]; !slices.Equal(got, want) {
			t.Errorf("%s: actions %v, but the commands accept %v", st, got, want)
		}
	}
}

func TestJobsAndStatusFollowTheCurrentRules(t *testing.T) {
	dir := t.TempDir()
	setRules := func(titles string) {
		t.Helper()
		writeFile(t, filepath.Join(dir, "config", "profile_rules.yaml"), `freshness: {max_age_hours: 24}
workplace_rules: {remote: {allowed_regions: [{region: "Europe", allowed_languages: ["en"]}]}}
stack_rules: {must_have_any: ["iOS"], title_must_have_any: [`+titles+`]}
`, 0o600)
	}
	store, err := db.Open(t.Context(), filepath.Join(dir, "data", "jobs.db"))
	if err != nil {
		t.Fatal(err)
	}
	for _, st := range declaredStatuses(t) {
		for _, title := range []string{"iOS Engineer", "Media Buyer"} {
			j := &job.Job{Posting: job.Posting{Source: "himalayas", ExternalID: string(st) + title, Company: "Acme", Title: title,
				Location: "Remote - Europe", Workplace: job.Remote, PublishedAt: time.Now().AddDate(0, 0, -7),
				Description: "You will work on the campaigns of our iOS apps."}, Language: "en", Status: st, Reason: "why it stopped",
				AuditCategory: "GAP_PARCIAL"}
			if err := store.InsertJob(t.Context(), j); err != nil {
				t.Fatal(err)
			}
		}
	}
	store.Close()

	setRules("")
	before := listJobs(t, dir).Jobs
	setRules(`"iOS"`)
	after := listJobs(t, dir).Jobs
	moved := 0
	for i, was := range before {
		want := was
		if was.Title == "Media Buyer" && (was.Group == groupNeedsYou || was.Group == groupQueue) {
			want.Status, want.Group, want.Reason = job.StatusSkippedRules, groupOut, "stack: the title mentions none of iOS"
			want.Actions = []jobAction{actionMarkApplied}
			moved++
		}
		if !reflect.DeepEqual(after[i], want) {
			t.Errorf("a %s %s under rules that want iOS in the title = %+v, want %+v", was.Status, was.Title, after[i], want)
		}
	}
	if moved == 0 {
		t.Fatalf("no job waits in %+v", before)
	}

	out, err := run(t, dir, "status", "--json")
	if err != nil {
		t.Fatal(err)
	}
	var status struct {
		Counts        []statusCount
		Queue, Review []statusJob
	}
	if err := json.Unmarshal([]byte(out), &status); err != nil {
		t.Fatal(err)
	}
	listed := map[job.Status][]int64{}
	for _, j := range after {
		listed[j.Status] = append(listed[j.Status], j.ID)
	}
	for _, j := range slices.Concat(status.Queue, status.Review) {
		if !slices.Contains(listed[j.Status], j.ID) {
			t.Errorf("status has #%d as %s, and jobs does not", j.ID, j.Status)
		}
	}
	if got, want := len(status.Queue), len(listed[job.StatusQueued]); got != want || got == 0 {
		t.Errorf("status has %d jobs in the queue, and jobs has %d", got, want)
	}
	if got, want := len(status.Review), len(listed[job.StatusReviewGeo])+len(listed[job.StatusGapPartial]); got != want || got == 0 {
		t.Errorf("status has %d jobs to review, and jobs has %d", got, want)
	}
	for _, c := range status.Counts {
		if !slices.Contains(leftOut, c.Status) && c.Count != len(listed[c.Status]) {
			t.Errorf("status counts %d %s, and jobs lists %d", c.Count, c.Status, len(listed[c.Status]))
		}
	}

	setRules("")
	if again := listJobs(t, dir).Jobs; !reflect.DeepEqual(again, before) {
		t.Errorf("the rules are back as they were, but jobs went from %+v to %+v", before, again)
	}
}

func TestJobsReadTheLanguageThatWasNotKnown(t *testing.T) {
	dir := t.TempDir()
	writeFile(t, filepath.Join(dir, "config", "profile_rules.yaml"), `freshness: {max_age_hours: 24}
workplace_rules: {remote: {allowed_regions: [{region: "Europe", allowed_languages: ["en"]}]}}
stack_rules: {must_have_any: ["iOS"]}
`, 0o600)
	store, err := db.Open(t.Context(), filepath.Join(dir, "data", "jobs.db"))
	if err != nil {
		t.Fatal(err)
	}
	if err := store.InsertJob(t.Context(), &job.Job{Posting: job.Posting{Source: "himalayas", ExternalID: "1", Company: "Acme",
		Title: "iOS Developer", Location: "Remote - Ukraine", Workplace: job.Remote, PublishedAt: time.Now(),
		Description: "Ми шукаємо розробника мобільних застосунків, який вміє працювати в команді."}, Status: job.StatusSkippedDomain}); err != nil {
		t.Fatal(err)
	}
	store.Close()
	got := listJobs(t, dir).Jobs[0]
	if got.Group != groupOut || got.Reason != `remote:Europe: language "uk" not in [en]` {
		t.Errorf("a job in Ukrainian where only English is accepted is in %s: %q", got.Group, got.Reason)
	}
}

func TestJobsCountsTheDaysFromTheFirstTimeSeen(t *testing.T) {
	a := jobsFixture(t)
	companies := func(days int) []string {
		t.Helper()
		r, err := buildJobs(t.Context(), a, days)
		if err != nil {
			t.Fatal(err)
		}
		return mapped(r.Jobs, func(j unsentJob) string { return j.Company })
	}
	for company, days := range map[string]int{"Norte Pagamentos": 2, "Quill & Co": 29, "Granite Security": 31} {
		if slices.Contains(companies(days-1), company) || !slices.Contains(companies(days), company) {
			t.Errorf("%s was first seen %d days ago: listed with --days %d or missing with --days %d", company, days, days-1, days)
		}
	}
	if _, err := run(t, t.TempDir(), "jobs", "--days", "0"); err == nil || !strings.Contains(err.Error(), "--days") {
		t.Errorf("jobs --days 0 = %v, want an error about --days", err)
	}
}

func TestJobsOnEmptyDatabase(t *testing.T) {
	dir := t.TempDir()
	out, err := run(t, dir, "jobs", "--json")
	if err != nil {
		t.Fatal(err)
	}
	if jobs, ok := statusFields(t, []byte(out))["jobs"].([]any); !ok || len(jobs) != 0 {
		t.Errorf("jobs = %s, want an empty list", out)
	}
	if out, err := run(t, dir, "jobs"); err != nil || out != "Jobs without an application (0; newest first)\n" {
		t.Errorf("jobs = %q, %v", out, err)
	}
}

func jobsToActOn(t *testing.T) string {
	t.Helper()
	dir := t.TempDir()
	for name, content := range map[string]string{
		"config/profile_rules.yaml": "freshness: {same_day_only: true}\nworkplace_rules: {remote: {allowed_regions: [{region: Worldwide}]}}\nstack_rules: {must_have_any: [\"Swift\"]}\n",
		"config/master_cv.yaml":     "personal: {name: \"Ana Souza\", email: \"ana@souza.test\"}\nskills: [{name: \"Swift\"}]\n",
	} {
		writeFile(t, filepath.Join(dir, name), content, 0o600)
	}
	store, err := db.Open(t.Context(), filepath.Join(dir, "data", "jobs.db"))
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	for i, j := range []job.Job{
		{Posting: job.Posting{Company: "Atlas Grocery", Title: "Swift Engineer"}, Status: job.StatusRejected},
		{Posting: job.Posting{Company: "Kite Freight", Title: "Java Engineer"}, Status: job.StatusFailed},
		{Posting: job.Posting{Company: "Papaya Travel", Title: "Swift Engineer"}, Status: job.StatusQueued},
	} {
		j.ExternalID, j.Workplace = strconv.Itoa(i), job.Remote
		if err := store.InsertJob(t.Context(), &j); err != nil {
			t.Fatal(err)
		}
	}
	return dir
}

func TestJobsRequeuedReportOneResultEach(t *testing.T) {
	out, err := run(t, jobsToActOn(t), "requeue", "--json", "1", "2", "3", "9")
	if err != nil {
		t.Fatal(err)
	}
	golden(t, "requeue.golden.json", []byte(out))
}

func TestJobsMarkedAppliedReportOneResultEach(t *testing.T) {
	out, err := run(t, jobsToActOn(t), "mark-applied", "--json", "3", "3", "9")
	if err != nil {
		t.Fatal(err)
	}
	var got jobResults
	if err := json.Unmarshal([]byte(out), &got); err != nil {
		t.Fatal(err)
	}
	const cooldown = "company cooldown until "
	if !strings.HasPrefix(got.Results[0].Detail, cooldown) {
		t.Errorf("detail = %q, want the end of the cooldown", got.Results[0].Detail)
	}
	got.Results[0].Detail = cooldown
	want := []jobResult{
		{ID: 3, Company: "Papaya Travel", Title: "Swift Engineer", Status: job.StatusSubmitted, Detail: cooldown},
		{ID: 3, Company: "Papaya Travel", Title: "Swift Engineer", Status: job.StatusSubmitted,
			Error: "Papaya Travel — Swift Engineer is already SUBMITTED"},
		{ID: 9, Error: "job #9 not found"},
	}
	if !slices.Equal(got.Results, want) {
		t.Errorf("mark-applied = %+v, want %+v", got.Results, want)
	}
}
