package cli

import (
	"context"
	"errors"
	"fmt"
	"io"
	"maps"
	"slices"
	"time"

	"github.com/spf13/cobra"

	"github.com/httpepo/kalico/internal/app"
	"github.com/httpepo/kalico/internal/applicator"
	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/db"
	"github.com/httpepo/kalico/internal/job"
	"github.com/httpepo/kalico/internal/textutil"
)

type jobGroup string

const (
	groupNeedsYou jobGroup = "needs_you"
	groupQueue    jobGroup = "queue"
	groupFailed   jobGroup = "failed"
	groupUnfit    jobGroup = "unfit"
	groupOut      jobGroup = "out"
)

var jobGroups = map[job.Status]jobGroup{
	job.StatusReviewGeo:            groupNeedsYou,
	job.StatusGapPartial:           groupNeedsYou,
	job.StatusSkippedTextareas:     groupNeedsYou,
	job.StatusSkippedLowConfidence: groupNeedsYou,
	job.StatusSkippedDomain:        groupNeedsYou,
	job.StatusSkippedCaptcha:       groupNeedsYou,
	job.StatusSkippedLogin:         groupNeedsYou,
	job.StatusSkippedMedia:         groupNeedsYou,
	job.StatusSkippedFormat:        groupNeedsYou,
	job.StatusNew:                  groupQueue,
	job.StatusQueued:               groupQueue,
	job.StatusFailed:               groupFailed,
	job.StatusRejected:             groupUnfit,
	job.StatusSkippedRules:         groupOut,
	job.StatusSkippedCooldown:      groupOut,
	job.StatusSkippedClosed:        groupOut,
}

var listedAtAnyAge = []job.Status{job.StatusQueued, job.StatusReviewGeo, job.StatusGapPartial, job.StatusFailed}

type jobAction string

const (
	actionRequeue     jobAction = "requeue"
	actionMarkApplied jobAction = "mark_applied"
)

func newJobsCmd(g *globals) *cobra.Command {
	var days int
	var asJSON bool
	cmd := &cobra.Command{
		Use:   "jobs",
		Short: "List the jobs found and not applied to, and why",
		Long: `Lists the jobs without an application, newest posting first, in five groups:
needs_you (a doubt only you can settle, or a form only you can fill in), queue,
failed, unfit (your resume lacks what they ask for) and out (your rules, the
company cooldown or a closed posting).

It lists the jobs first seen in the last --days days, and those that status
lists (queued, in review or FAILED) whatever their age. A job of needs_you or
queue shows in out while the current profile_rules.yaml refuses it, age apart.

With --json it prints one JSON object (schema 1) for the macOS app, with the
commands each job accepts: requeue, mark-applied or both.`,
		Args: cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			if days < 1 {
				return errors.New("--days must be 1 or more")
			}
			a, err := g.open(cmd, config.Needs{})
			if err != nil {
				return err
			}
			defer a.Close()
			r, err := buildJobs(cmd.Context(), a, days)
			if err != nil {
				return err
			}
			if asJSON {
				return printJSON(cmd, r)
			}
			writeJobsText(cmd.OutOrStdout(), r)
			return nil
		},
	}
	cmd.Flags().IntVar(&days, "days", 30, "list the jobs first seen in this many days")
	cmd.Flags().BoolVar(&asJSON, "json", false, "print the list as JSON")
	cmd.AddCommand(newJobsShowCmd(g))
	return cmd
}

const jobsSchema = 1

type jobsReport struct {
	Schema       int         `json:"schema"`
	GeneratedAt  time.Time   `json:"generated_at"`
	CooldownDays int         `json:"cooldown_days"`
	Jobs         []unsentJob `json:"jobs"`
}

type unsentJob struct {
	ID          int64         `json:"id"`
	Status      job.Status    `json:"status"`
	Group       jobGroup      `json:"group"`
	Company     string        `json:"company"`
	Title       string        `json:"title"`
	Location    string        `json:"location"`
	Workplace   job.Workplace `json:"workplace"`
	Locations   []string      `json:"locations"`
	Source      string        `json:"source"`
	Link        string        `json:"link"`
	PostedAt    time.Time     `json:"posted_at"`
	Reason      string        `json:"reason"`
	AfterSubmit bool          `json:"after_submit"`
	Actions     []jobAction   `json:"actions"`
}

func buildJobs(ctx context.Context, a *app.App, days int) (*jobsReport, error) {
	loc := time.Local
	profile, profileErr := config.LoadProfileRules(a.Config.Path(config.ProfileRulesFile))
	if profileErr == nil {
		loc, a.Config.Rules = profile.Freshness.Location(), profile
	}
	in := func(t time.Time) time.Time { return t.In(loc).Truncate(time.Second) }
	now := a.Store.Now()
	jobs, err := a.Store.UnsentJobs(ctx, now.AddDate(0, 0, -days), slices.Sorted(maps.Keys(jobGroups)), listedAtAnyAge)
	if err != nil {
		return nil, err
	}
	if profileErr == nil {
		if err := moveRefusedOut(ctx, a, jobs); err != nil {
			return nil, err
		}
	}
	return &jobsReport{Schema: jobsSchema, GeneratedAt: in(now), CooldownDays: a.Engine().Application.CooldownDays,
		Jobs: mapped(jobs, func(j db.UnsentJob) unsentJob {
			return unsentJob{ID: j.ID, Status: j.Status, Group: jobGroups[j.Status], Company: j.Company, Title: j.Title,
				Location: j.Location, Source: j.Source, Link: firstNonEmpty(j.ApplyURL, j.URL, j.ApplyEmail),
				Workplace: j.Workplace, Locations: distinctLocations(&job.Posting{Location: j.Location, Locations: j.Locations}),
				PostedAt: in(j.PostedAt), Reason: j.Reason, AfterSubmit: applicator.Unconfirmed(j.Reason),
				Actions: jobActions(&job.Job{Status: j.Status, AuditCategory: j.AuditCategory, Reason: j.Reason})}
		})}, nil
}

func moveRefusedOut(ctx context.Context, a *app.App, jobs []db.UnsentJob) error {
	engine := a.Rules()
	for i, listed := range jobs {
		if group := jobGroups[listed.Status]; group != groupNeedsYou && group != groupQueue {
			continue
		}
		j, err := a.Store.GetJob(ctx, listed.ID)
		if err != nil {
			return err
		}
		if j == nil {
			continue
		}
		if d := engine.EvaluateIgnoringAge(ctx, j); !d.Accept {
			jobs[i].Status, jobs[i].Reason, jobs[i].AuditCategory = job.StatusSkippedRules, d.Reason, ""
		}
	}
	return nil
}

func jobActions(j *job.Job) []jobAction {
	if applicator.CanRequeue(j) {
		return []jobAction{actionRequeue, actionMarkApplied}
	}
	return []jobAction{actionMarkApplied}
}

func writeJobsText(out io.Writer, r *jobsReport) {
	fmt.Fprintf(out, "Jobs without an application (%d; newest first)\n", len(r.Jobs))
	if len(r.Jobs) == 0 {
		return
	}
	w := table(out)
	fmt.Fprintln(w, "  ID\tGROUP\tAGE\tCOMPANY\tTITLE\tWHY")
	for _, j := range r.Jobs {
		fmt.Fprintf(w, "  %d\t%s\t%s\t%s\t%s\t%s\n", j.ID, j.Group, age(r.GeneratedAt, j.PostedAt),
			textutil.Truncate(j.Company, 24), textutil.Truncate(j.Title, 40), textutil.Truncate(j.Reason, 70))
	}
	w.Flush()
}

type jobResults struct {
	Schema  int         `json:"schema"`
	Results []jobResult `json:"results"`
}

type jobResult struct {
	ID      int64      `json:"id"`
	Company string     `json:"company"`
	Title   string     `json:"title"`
	Status  job.Status `json:"status"`
	Detail  string     `json:"detail"`
	Error   string     `json:"error"`
}

func printJobResults(cmd *cobra.Command, results []jobResult) error {
	return printJSON(cmd, jobResults{Schema: jobsSchema, Results: results})
}
