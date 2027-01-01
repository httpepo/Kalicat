package cli

import (
	"encoding/json"
	"fmt"
	"io"
	"slices"
	"strings"

	"github.com/spf13/cobra"

	"github.com/httpepo/kalico/internal/app"
	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/job"
	"github.com/httpepo/kalico/internal/matcher"
	"github.com/httpepo/kalico/internal/textutil"
)

const jobSchema = 1

type jobDetails struct {
	Schema      int           `json:"schema"`
	ID          int64         `json:"id"`
	Workplace   job.Workplace `json:"workplace"`
	Locations   []string      `json:"locations"`
	Salary      *jobSalary    `json:"salary"`
	Description string        `json:"description"`
	Skills      jobSkills     `json:"skills"`
	Summary     string        `json:"summary"`
}

type jobSalary struct {
	Text     string  `json:"text"`
	Currency string  `json:"currency"`
	Min      float64 `json:"min"`
	Max      float64 `json:"max"`
	Period   string  `json:"period"`
}

type jobSkills struct {
	Matched []string `json:"matched"`
	Missing []string `json:"missing"`
}

var periodNames = map[job.SalaryPeriod]string{job.PerHour: "hour", job.PerMonth: "month", job.PerYear: "year"}

func newJobsShowCmd(g *globals) *cobra.Command {
	var asJSON bool
	cmd := &cobra.Command{
		Use:   "show <job id>",
		Short: "Print what a job says and how the resume fits it",
		Long: `Prints the workplace, the locations, the salary and the text of a job, the skills
of master_cv.yaml it asks for, in the order of the resume, and those that the
auditor or the matching found missing, without the ignored_gaps of
profile_rules.yaml.

With --json it prints one JSON object (schema 1) for the macOS app.`,
		Args: cobra.ExactArgs(1),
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
			j, err := a.Store.GetJob(cmd.Context(), ids[0])
			if err != nil {
				return err
			}
			if j == nil {
				return fmt.Errorf("job #%d not found", ids[0])
			}
			d := describeJob(a, j)
			if asJSON {
				return printJSON(cmd, d)
			}
			writeJobText(cmd.OutOrStdout(), j, d)
			return nil
		},
	}
	cmd.Flags().BoolVar(&asJSON, "json", false, "print the job as JSON")
	return cmd
}

func describeJob(a *app.App, j *job.Job) *jobDetails {
	d := &jobDetails{Schema: jobSchema, ID: j.ID, Workplace: j.Workplace, Locations: distinctLocations(&j.Posting),
		Description: textutil.Paragraphs(j.DescriptionHTML, j.Description), Skills: jobSkills{Matched: []string{}, Missing: []string{}}}
	if text, s, _ := job.PostedSalary(&j.Posting); text != "" {
		d.Salary = &jobSalary{Text: text, Currency: s.Currency, Min: s.Min, Max: s.Max, Period: periodNames[s.Period]}
	}
	var v matcher.Verdict
	json.Unmarshal([]byte(j.AuditJSON), &v)
	d.Summary = v.Summary

	a.Config.CV, _ = config.LoadMasterCV(a.Config.Path(config.MasterCVFile))
	var ignored []string
	if r, err := config.LoadProfileRules(a.Config.Path(config.ProfileRulesFile)); err == nil {
		ignored = r.IgnoredGaps
	}
	ont := a.Ontology()
	if a.Config.CV != nil {
		d.Skills.Matched = append(d.Skills.Matched, a.Resume(nil, ont).Requested(j)...)
	}
	d.Skills.Missing = append(d.Skills.Missing, matcher.Missing(j, ont, a.Config.CV, ignored)...)
	return d
}

func distinctLocations(p *job.Posting) []string {
	out := []string{}
	for _, l := range p.AllLocations() {
		if !slices.Contains(out, l) {
			out = append(out, l)
		}
	}
	return out
}

func writeJobText(out io.Writer, j *job.Job, d *jobDetails) {
	fmt.Fprintf(out, "#%d %s at %s\n", j.ID, j.Title, j.Company)
	fmt.Fprintf(out, "Workplace: %s, in %s\n", firstNonEmpty(string(d.Workplace), "not said"),
		firstNonEmpty(strings.Join(d.Locations, " / "), "no place"))
	if d.Salary != nil {
		fmt.Fprintf(out, "Salary: %s\n", d.Salary.Text)
	}
	for _, line := range []struct{ name, text string }{{"You have", strings.Join(d.Skills.Matched, ", ")},
		{"Missing", strings.Join(d.Skills.Missing, ", ")}, {"Auditor", d.Summary}} {
		if line.text != "" {
			fmt.Fprintf(out, "%s: %s\n", line.name, line.text)
		}
	}
	if d.Description != "" {
		fmt.Fprintf(out, "\n%s\n", d.Description)
	}
}
