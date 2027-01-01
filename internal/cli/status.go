package cli

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"slices"
	"sort"
	"strings"
	"text/tabwriter"
	"time"

	"github.com/spf13/cobra"

	"github.com/httpepo/kalico/internal/app"
	"github.com/httpepo/kalico/internal/applicator"
	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/db"
	"github.com/httpepo/kalico/internal/job"
	"github.com/httpepo/kalico/internal/matcher"
	"github.com/httpepo/kalico/internal/textutil"
)

// statusOrder is the display order of the pipeline counters.
var statusOrder = []job.Status{
	job.StatusNew, job.StatusQueued, job.StatusSubmitted, job.StatusConfirmed,
	job.StatusReviewGeo, job.StatusGapPartial, job.StatusRejected, job.StatusSkippedRules, job.StatusDuplicate,
	job.StatusSkippedCooldown, job.StatusSkippedDomain, job.StatusSkippedCaptcha, job.StatusSkippedLogin,
	job.StatusSkippedMedia, job.StatusSkippedTextareas, job.StatusSkippedLowConfidence, job.StatusSkippedClosed, job.StatusSkippedFormat,
	job.StatusFailed,
}

func newStatusCmd(g *globals) *cobra.Command {
	var o statusOptions
	cmd := &cobra.Command{
		Use:   "status",
		Short: "Show pipeline counters, today's quota, the queue and recent applications",
		Long: `Prints today's application quota, whether job-engine pause holds the apply
daemon, the job counters per pipeline status, the next queued jobs (fresh < 4h
first), the FAILED jobs with their requeues, the latest applications, the last
run of every source, the circuit breakers and the size of the company/visa
tables.

With --json it prints one JSON object (schema 1) for the macOS app: every
queued, review and FAILED job, the latest --limit applications, and also the
launchd agents, the last cycle, the time of the next application, the
applications and searches of the day, the skills the jobs asked for and the
resume lacks, the recent activity, and the companies that answered with an
interview or an offer in the last 7 days.

The queue and the review leave out the jobs that the current profile_rules.yaml
refuses, which jobs shows in out. The counters keep the status of each job.

--review lists the jobs the auditor sent to manual review (REVIEW_GEO and
GAP_PARTIAL) with their links, so you can apply to them by hand.
--reset-breakers resumes adapters paused after 3 consecutive failures.`,
		Args: cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			a, err := g.open(cmd, config.Needs{})
			if err != nil {
				return err
			}
			defer a.Close()
			return printStatus(cmd, a, o)
		},
	}
	cmd.Flags().IntVar(&o.limit, "limit", 10, "rows per table")
	cmd.Flags().BoolVar(&o.review, "review", false, "list the jobs waiting for manual review")
	cmd.Flags().BoolVar(&o.reset, "reset-breakers", false, "resume every paused applicator adapter")
	cmd.Flags().BoolVar(&o.json, "json", false, "print the report as JSON")
	return cmd
}

type statusOptions struct {
	limit               int
	review, reset, json bool
}

func printStatus(cmd *cobra.Command, a *app.App, o statusOptions) error {
	if o.reset {
		if err := a.Store.ResetAdapters(cmd.Context()); err != nil {
			return err
		}
		notice := cmd.OutOrStdout()
		if o.json {
			notice = cmd.ErrOrStderr()
		}
		fmt.Fprint(notice, "circuit breakers reset\n\n")
	}
	r, err := buildStatus(cmd.Context(), a, o.limit)
	if err != nil {
		return err
	}
	if o.json {
		return printJSON(cmd, r)
	}
	writeStatusText(cmd.OutOrStdout(), r, o)
	return nil
}

func printJSON(cmd *cobra.Command, v any) error {
	enc := json.NewEncoder(cmd.OutOrStdout())
	enc.SetEscapeHTML(false)
	enc.SetIndent("", "  ")
	return enc.Encode(v)
}

const statusSchema = 1

type statusReport struct {
	Schema            int                 `json:"schema"`
	GeneratedAt       time.Time           `json:"generated_at"`
	Timezone          string              `json:"timezone"`
	Agents            []statusAgent       `json:"agents"`
	Cycle             *statusCycle        `json:"cycle"`
	PausedSince       *time.Time          `json:"paused_since"`
	NextApplicationAt *time.Time          `json:"next_application_at"`
	Quota             statusQuota         `json:"quota"`
	Day               statusDay           `json:"day"`
	Counts            []statusCount       `json:"counts"`
	Queue             []statusJob         `json:"queue"`
	Review            []statusJob         `json:"review"`
	Failed            []failedJob         `json:"failed"`
	Applications      []statusApplication `json:"applications"`
	Sources           []statusSource      `json:"sources"`
	Breakers          []statusBreaker     `json:"breakers"`
	Boards            map[string]int      `json:"boards"`
	VisaSponsors      int                 `json:"visa_sponsors"`
	MissingSkills     []statusSkill       `json:"missing_skills"`
	Activity          []statusActivity    `json:"activity"`
	Replies           []statusReply       `json:"replies"`
}

type statusCycle struct {
	StartedAt  time.Time `json:"started_at"`
	FinishedAt time.Time `json:"finished_at,omitzero"`
	NextAt     time.Time `json:"next_at,omitzero"`
	Error      string    `json:"error"`
}

type statusQuota struct {
	Day       string `json:"day"`
	Submitted int    `json:"submitted"`
	MaxPerDay int    `json:"max_per_day"`
}

type statusDay struct {
	StartsAt     time.Time        `json:"starts_at"`
	Applications []dayApplication `json:"applications"`
	Searches     []daySearch      `json:"searches"`
}

type dayApplication struct {
	At      time.Time `json:"at"`
	Company string    `json:"company"`
	Title   string    `json:"title"`
}

type daySearch struct {
	At      time.Time `json:"at"`
	NewJobs int       `json:"new_jobs"`
}

type statusCount struct {
	Status job.Status `json:"status"`
	Count  int        `json:"count"`
}

type statusJob struct {
	ID       int64      `json:"id"`
	Status   job.Status `json:"status"`
	Company  string     `json:"company"`
	Title    string     `json:"title"`
	Score    float64    `json:"score"`
	Region   string     `json:"region"`
	Link     string     `json:"link"`
	PostedAt time.Time  `json:"posted_at"`
	Reason   string     `json:"reason"`
}

type failedJob struct {
	statusJob
	Requeues    int    `json:"requeues"`
	AfterSubmit bool   `json:"after_submit"`
	Screenshot  string `json:"screenshot,omitempty"`
}

type statusApplication struct {
	ID         int64      `json:"id"`
	JobID      int64      `json:"job_id"`
	Company    string     `json:"company"`
	Title      string     `json:"title"`
	StartedAt  time.Time  `json:"started_at"`
	Channel    string     `json:"channel"`
	Status     job.Status `json:"status"`
	Detail     string     `json:"detail"`
	ResumePath string     `json:"resume_path,omitempty"`
}

type statusSource struct {
	Source    string    `json:"source"`
	StartedAt time.Time `json:"started_at"`
	Fetched   int       `json:"fetched"`
	Inserted  int       `json:"inserted"`
	Error     string    `json:"error"`
}

type statusBreaker struct {
	Adapter             string    `json:"adapter"`
	ConsecutiveFailures int       `json:"consecutive_failures"`
	PausedAt            time.Time `json:"paused_at,omitzero"`
	RetryAt             time.Time `json:"retry_at,omitzero"`
	LastError           string    `json:"last_error"`
}

type statusSkill struct {
	Name string `json:"name"`
	Jobs int    `json:"jobs"`
}

type statusActivity struct {
	At   time.Time       `json:"at"`
	Kind db.ActivityKind `json:"kind"`
	*activityJob
	*activityCollection
}

type activityJob struct {
	JobID   int64  `json:"job_id"`
	Company string `json:"company"`
	Title   string `json:"title"`
	Detail  string `json:"detail,omitempty"`
}

type activityCollection struct {
	Count   int      `json:"count"`
	Sources []string `json:"sources"`
}

type statusReply struct {
	ApplicationID int64         `json:"application_id"`
	Company       string        `json:"company"`
	Title         string        `json:"title"`
	Kind          job.ReplyKind `json:"kind"`
	ReceivedAt    time.Time     `json:"received_at"`
}

const (
	missingSkillsWindow = 30 * 24 * time.Hour
	activityLimit       = 50
	repliesWindow       = 7 * 24 * time.Hour
)

func buildStatus(ctx context.Context, a *app.App, limit int) (*statusReport, error) {
	loc, fresh := time.Local, 4.0
	isRefused := func(*job.Job) bool { return false }
	profile, profileErr := config.LoadProfileRules(a.Config.Path(config.ProfileRulesFile))
	if profileErr == nil {
		loc, fresh = profile.Freshness.Location(), profile.Freshness.IdealMaxAgeHours
		a.Config.Rules = profile
		engine := a.Rules()
		isRefused = func(j *job.Job) bool { return !engine.EvaluateIgnoringAge(ctx, j).Accept }
	}
	now := a.Store.Now().In(loc)
	in := func(t time.Time) time.Time { return t.In(loc).Truncate(time.Second) }
	eng := a.Engine()
	r := &statusReport{Schema: statusSchema, GeneratedAt: in(now), Timezone: loc.String(), Agents: launchAgents()}

	if c, ok, err := a.Store.LastCycle(ctx); err != nil {
		return nil, err
	} else if ok {
		r.Cycle = &statusCycle{StartedAt: in(c.StartedAt), FinishedAt: in(c.FinishedAt), NextAt: in(c.NextAt), Error: c.Error}
	}
	if since, paused, err := a.Store.ApplyingPausedSince(ctx); err != nil {
		return nil, err
	} else if paused {
		r.PausedSince = new(in(since))
	}

	midnight := time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, loc)
	today, err := a.Store.SubmittedSince(ctx, midnight)
	if err != nil {
		return nil, err
	}
	r.Quota = statusQuota{Day: now.Format(time.DateOnly), Submitted: today, MaxPerDay: eng.Application.MaxPerDay}

	r.Day.StartsAt = midnight
	sent, err := a.Store.SentSince(ctx, midnight)
	if err != nil {
		return nil, err
	}
	slices.Reverse(sent)
	byEngine := slices.DeleteFunc(sent, func(ap db.Application) bool { return ap.Channel == job.ChannelManual })
	r.Day.Applications = mapped(byEngine, func(ap db.Application) dayApplication {
		return dayApplication{At: in(ap.StartedAt), Company: ap.Company, Title: ap.Title}
	})
	searches, err := a.Store.CollectionsSince(ctx, midnight)
	if err != nil {
		return nil, err
	}
	r.Day.Searches = mapped(searches, func(c db.Collection) daySearch { return daySearch{At: in(c.At), NewJobs: c.NewJobs} })

	counts, err := a.Store.CountByStatus(ctx)
	if err != nil {
		return nil, err
	}
	r.Counts = orderedCounts(counts)

	summary := func(j *job.Job) statusJob {
		return statusJob{ID: j.ID, Status: j.Status, Company: j.Company, Title: j.Title, Score: j.Score, Region: j.Region,
			Link: firstNonEmpty(j.ApplyURL, j.URL, j.ApplyEmail), PostedAt: in(j.EffectivePublishedAt()), Reason: j.Reason}
	}
	review, err := a.Store.JobsByStatus(ctx, job.StatusReviewGeo, job.StatusGapPartial)
	if err != nil {
		return nil, err
	}
	r.Review = mapped(slices.DeleteFunc(review, isRefused), summary)

	queued, err := a.Store.JobsByStatus(ctx, job.StatusQueued)
	if err != nil {
		return nil, err
	}
	queued = slices.DeleteFunc(queued, isRefused)
	sort.SliceStable(queued, func(i, k int) bool {
		fi := now.Sub(queued[i].EffectivePublishedAt()).Hours() <= fresh
		fk := now.Sub(queued[k].EffectivePublishedAt()).Hours() <= fresh
		if fi != fk {
			return fi
		}
		return queued[i].Score > queued[k].Score
	})
	r.Queue = mapped(queued, summary)
	if next, ok, err := a.Store.NextApplication(ctx); err != nil {
		return nil, err
	} else if ok && next.After(now) && r.PausedSince == nil && len(queued) > 0 {
		r.NextApplicationAt = new(in(next))
	}

	failed, err := a.Store.JobsByStatus(ctx, job.StatusFailed)
	if err != nil {
		return nil, err
	}
	screenshots := applicator.Screenshots(eng.Paths.LogsDir)
	r.Failed = mapped(failed, func(j *job.Job) failedJob {
		return failedJob{statusJob: summary(j), Requeues: j.Requeues, AfterSubmit: applicator.Unconfirmed(j.Reason),
			Screenshot: screenshots[j.ID]}
	})

	apps, err := a.Store.RecentApplications(ctx, limit)
	if err != nil {
		return nil, err
	}
	r.Applications = mapped(apps, func(ap db.Application) statusApplication {
		return statusApplication{ID: ap.ID, JobID: ap.JobID, Company: ap.Company, Title: ap.Title, StartedAt: in(ap.StartedAt),
			Channel: ap.Channel, Status: ap.Status, Detail: ap.Detail, ResumePath: ap.ResumePath}
	})

	runs, err := a.Store.LatestSourceRuns(ctx)
	if err != nil {
		return nil, err
	}
	r.Sources = mapped(runs, func(run db.SourceRun) statusSource {
		return statusSource{Source: run.Source, StartedAt: in(run.StartedAt), Fetched: run.Fetched, Inserted: run.Inserted,
			Error: run.Error}
	})

	states, err := a.Store.AdapterStates(ctx)
	if err != nil {
		return nil, err
	}
	r.Breakers = mapped(states, func(s db.AdapterState) statusBreaker {
		b := statusBreaker{Adapter: s.Adapter, ConsecutiveFailures: s.ConsecutiveFailures, LastError: s.LastError}
		if s.Paused {
			b.PausedAt = in(s.PausedAt)
			b.RetryAt = b.PausedAt.Add(time.Duration(eng.Application.BreakerCooldownHours) * time.Hour)
		}
		return b
	})

	if r.Boards, err = a.Store.BoardCounts(ctx); err != nil {
		return nil, err
	}
	if r.VisaSponsors, err = a.Store.VisaSponsorCount(ctx); err != nil {
		return nil, err
	}

	var missing []matcher.MissingSkill
	if cv, err := config.LoadMasterCV(a.Config.Path(config.MasterCVFile)); err == nil && profileErr == nil {
		decisions, err := a.Store.DecisionsSince(ctx, now.Add(-missingSkillsWindow), job.StatusRejected, job.StatusGapPartial)
		if err != nil {
			return nil, err
		}
		missing = matcher.MissingSkills(decisions, cv, profile.IgnoredGaps)
	}
	r.MissingSkills = mapped(missing, func(m matcher.MissingSkill) statusSkill { return statusSkill(m) })

	activity, err := a.Store.RecentActivity(ctx, activityLimit)
	if err != nil {
		return nil, err
	}
	r.Activity = mapped(activity, func(ac db.Activity) statusActivity {
		if ac.Kind == db.ActivityNewJobs {
			return statusActivity{At: in(ac.At), Kind: ac.Kind, activityCollection: &activityCollection{ac.Count, ac.Sources}}
		}
		return statusActivity{At: in(ac.At), Kind: ac.Kind, activityJob: &activityJob{ac.JobID, ac.Company, ac.Title, ac.Detail}}
	})

	replied, err := a.Store.CardsWithGoodNewsSince(ctx, now.Add(-repliesWindow))
	if err != nil {
		return nil, err
	}
	r.Replies = mapped(replied, func(c db.Card) statusReply {
		return statusReply{ApplicationID: c.ID, Company: c.Company, Title: c.Title, Kind: c.Reply.Kind, ReceivedAt: in(c.Reply.ReceivedAt)}
	})
	return r, nil
}

func mapped[T, R any](rows []T, render func(T) R) []R {
	out := make([]R, len(rows))
	for i, row := range rows {
		out[i] = render(row)
	}
	return out
}

func writeStatusText(out io.Writer, r *statusReport, o statusOptions) {
	now := r.GeneratedAt
	fmt.Fprintf(out, "Today (%s, %s): %d/%d applications submitted\n", now.Format("Mon 02 Jan 15:04"), r.Timezone,
		r.Quota.Submitted, r.Quota.MaxPerDay)
	if r.PausedSince != nil {
		fmt.Fprintf(out, "Applying PAUSED since %s (job-engine resume applies again)\n", r.PausedSince.Format("Jan 02 15:04"))
	}
	fmt.Fprintf(out, "\nPipeline\n  %s\n", formatCounts(r.Counts))

	if o.review {
		fmt.Fprintf(out, "\nManual review (%d)\n", len(r.Review))
		if len(r.Review) == 0 {
			fmt.Fprint(out, "  nothing waiting\n")
		} else {
			w := table(out)
			fmt.Fprintln(w, "  ID\tCATEGORY\tAGE\tCOMPANY\tTITLE\tLINK\tWHY")
			for _, j := range r.Review {
				fmt.Fprintf(w, "  %d\t%s\t%s\t%s\t%s\t%s\t%s\n", j.ID, j.Status, age(now, j.PostedAt),
					textutil.Truncate(j.Company, 24), textutil.Truncate(j.Title, 40), j.Link, textutil.Truncate(j.Reason, 70))
			}
			w.Flush()
		}
	}

	fmt.Fprintf(out, "\nQueue (%d; next first)\n", len(r.Queue))
	if len(r.Queue) > 0 {
		w := table(out)
		fmt.Fprintln(w, "  ID\tAGE\tSCORE\tCOMPANY\tTITLE\tREGION")
		for _, j := range upTo(r.Queue, o.limit) {
			fmt.Fprintf(w, "  %d\t%s\t%.4f\t%s\t%s\t%s\n", j.ID, age(now, j.PostedAt), j.Score,
				textutil.Truncate(j.Company, 24), textutil.Truncate(j.Title, 48), j.Region)
		}
		w.Flush()
	}

	if len(r.Failed) > 0 {
		fmt.Fprintf(out, "\nFailed (%d)\n", len(r.Failed))
		w := table(out)
		fmt.Fprintln(w, "  ID\tCOMPANY\tTITLE\tREQUEUES\tWHY")
		for _, j := range upTo(r.Failed, o.limit) {
			fmt.Fprintf(w, "  %d\t%s\t%s\t%d\t%s\n", j.ID, textutil.Truncate(j.Company, 24), textutil.Truncate(j.Title, 40),
				j.Requeues, textutil.Truncate(j.Reason, 70))
		}
		w.Flush()
		fmt.Fprintf(out, "  (job-engine requeue <id> sends one again after the fix; a new build requeues them by itself,\n"+
			"   up to %d times each, but never the \"unconfirmed after submit\" ones: check the mailbox or the ATS first)\n",
			applicator.RequeueLimit)
	}

	fmt.Fprint(out, "\nRecent applications\n")
	if len(r.Applications) == 0 {
		fmt.Fprint(out, "  none yet\n")
	} else {
		w := table(out)
		fmt.Fprintln(w, "  WHEN\tSTATUS\tCHANNEL\tCOMPANY\tTITLE\tDETAIL")
		for _, ap := range r.Applications {
			fmt.Fprintf(w, "  %s\t%s\t%s\t%s\t%s\t%s\n", ap.StartedAt.Format("Jan 02 15:04"), ap.Status, ap.Channel,
				textutil.Truncate(ap.Company, 24), textutil.Truncate(ap.Title, 40), textutil.Truncate(ap.Detail, 60))
		}
		w.Flush()
	}

	fmt.Fprint(out, "\nSources (last run)\n")
	if len(r.Sources) == 0 {
		fmt.Fprint(out, "  never collected: run `job-engine collect`\n")
	} else {
		w := table(out)
		fmt.Fprintln(w, "  SOURCE\tLAST RUN\tFETCHED\tNEW\tERROR")
		for _, s := range r.Sources {
			fmt.Fprintf(w, "  %s\t%s\t%d\t%d\t%s\n", s.Source, age(now, s.StartedAt)+" ago", s.Fetched, s.Inserted,
				textutil.Truncate(s.Error, 70))
		}
		w.Flush()
	}

	var breakers []string
	for _, b := range r.Breakers {
		switch {
		case !b.PausedAt.IsZero():
			breakers = append(breakers, fmt.Sprintf("%s PAUSED since %s (half-open retry after %s): %s", b.Adapter,
				b.PausedAt.Format("Jan 02 15:04"), b.RetryAt.Format("Jan 02 15:04"), textutil.Truncate(b.LastError, 80)))
		case b.ConsecutiveFailures > 0:
			breakers = append(breakers, fmt.Sprintf("%s %d consecutive failure(s): %s", b.Adapter, b.ConsecutiveFailures,
				textutil.Truncate(b.LastError, 80)))
		}
	}
	fmt.Fprint(out, "\nCircuit breakers\n")
	if len(breakers) == 0 {
		fmt.Fprint(out, "  all adapters closed (healthy)\n")
	} else {
		fmt.Fprintf(out, "  %s\n  (job-engine status --reset-breakers resumes them now)\n", strings.Join(breakers, "\n  "))
	}

	fmt.Fprintf(out, "\nCompany boards: %s\nH-1B sponsors: %d\n", formatMap(r.Boards), r.VisaSponsors)
}

func upTo[T any](rows []T, n int) []T {
	if n >= 0 && n < len(rows) {
		return rows[:n]
	}
	return rows
}

func orderedCounts(counts map[job.Status]int) []statusCount {
	out := []statusCount{}
	for _, st := range statusOrder {
		if n := counts[st]; n > 0 {
			out = append(out, statusCount{st, n})
		}
	}
	var extra []statusCount
	for st, n := range counts {
		if n > 0 && !slices.Contains(statusOrder, st) {
			extra = append(extra, statusCount{st, n})
		}
	}
	slices.SortFunc(extra, func(a, b statusCount) int { return strings.Compare(string(a.Status), string(b.Status)) })
	return append(out, extra...)
}

func formatCounts(counts []statusCount) string {
	if len(counts) == 0 {
		return "no jobs yet"
	}
	parts := make([]string, len(counts))
	for i, c := range counts {
		parts[i] = fmt.Sprintf("%s %d", c.Status, c.Count)
	}
	return strings.Join(parts, " · ")
}

func formatMap(m map[string]int) string {
	if len(m) == 0 {
		return "none yet"
	}
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	parts := make([]string, len(keys))
	for i, k := range keys {
		parts[i] = fmt.Sprintf("%s %d", k, m[k])
	}
	return strings.Join(parts, " · ")
}

// age formats the time elapsed since t compactly: 45m, 3h12m, 2d4h.
func age(now, t time.Time) string {
	if t.IsZero() {
		return "?"
	}
	d := now.Sub(t)
	if d < 0 {
		d = 0
	}
	switch {
	case d < time.Hour:
		return fmt.Sprintf("%dm", int(d.Minutes()))
	case d < 24*time.Hour:
		return fmt.Sprintf("%dh%02dm", int(d.Hours()), int(d.Minutes())%60)
	default:
		return fmt.Sprintf("%dd%dh", int(d.Hours())/24, int(d.Hours())%24)
	}
}

func table(w io.Writer) *tabwriter.Writer { return tabwriter.NewWriter(w, 0, 2, 2, ' ', 0) }

func firstNonEmpty(values ...string) string {
	for _, v := range values {
		if strings.TrimSpace(v) != "" {
			return v
		}
	}
	return ""
}
