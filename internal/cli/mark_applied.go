package cli

import (
	"context"
	"errors"
	"fmt"

	"github.com/spf13/cobra"

	"github.com/httpepo/kalico/internal/app"
	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/db"
)

// markedByHand is the reason and detail of an application recorded by
// mark-applied.
const markedByHand = "applied by hand (job-engine mark-applied)"

func newMarkAppliedCmd(g *globals) *cobra.Command {
	var asJSON bool
	cmd := &cobra.Command{
		Use:   "mark-applied <job id>...",
		Short: "Record applications you made by hand",
		Long: `Records that you applied to these jobs yourself — typically the ones the engine
cannot apply to (no e-mail or whitelisted ATS form, SKIPPED_DOMAIN). Each job
becomes SUBMITTED with an application on the "manual" channel: status lists it,
and the company cooldown (application.company_cooldown_days) keeps the engine
away from the company's other jobs. The daily cap only counts the engine's own
applications.

A QUEUED job leaves the queue: mark it before you apply to it by hand, so the
daemon does not take it meanwhile. SUBMITTED and CONFIRMED jobs are refused.

With --json it prints one JSON object (schema 1) for the macOS app, with what
happened to each job, and exits 0 even when some were refused.`,
		Args: cobra.MinimumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			ids, err := jobIDs(args)
			if err != nil {
				return err
			}
			a, err := g.open(cmd, config.Needs{})
			if err != nil {
				return err
			}
			defer a.Close()
			results := mapped(ids, func(id int64) jobResult { return markApplied(cmd.Context(), a, id) })
			if asJSON {
				return printJobResults(cmd, results)
			}
			return reportMarked(cmd, results)
		},
	}
	cmd.Flags().BoolVar(&asJSON, "json", false, "print the result of each job as JSON")
	return cmd
}

func markApplied(ctx context.Context, a *app.App, id int64) jobResult {
	err := a.Store.MarkApplied(ctx, id, markedByHand)
	j, getErr := a.Store.GetJob(ctx, id)
	switch {
	case getErr != nil:
		return jobResult{ID: id, Error: getErr.Error()}
	case j == nil:
		return jobResult{ID: id, Error: fmt.Sprintf("job #%d not found", id)}
	}
	r := jobResult{ID: id, Company: j.Company, Title: j.Title, Status: j.Status}
	switch {
	case errors.Is(err, db.ErrStatusChanged):
		r.Error = fmt.Sprintf("%s — %s is already %s", j.Company, j.Title, j.Status)
	case err != nil:
		r.Error = err.Error()
	default:
		until := a.Store.Now().AddDate(0, 0, a.Engine().Application.CooldownDays)
		r.Detail = "company cooldown until " + until.Format("2006-01-02")
	}
	return r
}

func reportMarked(cmd *cobra.Command, results []jobResult) error {
	failures := 0
	for _, r := range results {
		if r.Error != "" {
			printf(cmd, "#%d: not marked: %s\n", r.ID, r.Error)
			failures++
			continue
		}
		printf(cmd, "#%d %s — %s: SUBMITTED by hand (%s)\n", r.ID, r.Company, r.Title, r.Detail)
	}
	if failures > 0 {
		return fmt.Errorf("%d job(s) not marked", failures)
	}
	return nil
}
