package cli

import (
	"encoding/json"
	"path/filepath"
	"strings"
	"testing"

	"github.com/httpepo/kalico/internal/db"
	"github.com/httpepo/kalico/internal/job"
)

const showResume = `personal: {name: "Ana Souza", email: "ana@souza.test"}
skills:
  - name: "SwiftUI"
  - name: "Swift"
  - name: "Core Data"
  - name: "Automated tests"
    aliases: ["XCTest"]
  - name: "In-app purchases"
    aliases: ["StoreKit"]
`

func jobToShow() *job.Job {
	return &job.Job{Status: job.StatusGapPartial, Reason: "one must-have missing: Kotlin",
		AuditJSON: `{"category": "GAP_PARCIAL", "missing_skills": ["Kotlin", "WebSockets"], "missing_requirements": ["GraphQL", "Kotlin"],
			"summary": "Strong Swift and payments, no Kotlin."}`,
		Posting: job.Posting{Source: "ashby", Company: "Kite Freight", Title: "iOS Engineer, Payments", Workplace: job.Remote,
			Location: "Remote", Locations: []string{"Remote", "Americas", "Americas"}, Salary: "US$ 130,000 - US$ 160,000 per year",
			DescriptionHTML: `<p>You will own <strong>payments</strong> in our iOS app, from the cart to the receipt.</p>
<h3>What we expect</h3>
<ul><li><p>Solid Swift &amp; SwiftUI</p></li><li>Some StoreKit, and XCTest</li><li>Three years with Kotlin</li></ul>
<p>We work remotely&nbsp;across the Americas.</p>`,
			Description: "You will own payments in our iOS app, from the cart to the receipt.\nWhat we expect\n- Solid Swift & SwiftUI\n" +
				"- Some StoreKit, and XCTest\n- Three years with Kotlin\nWe work remotely across the Americas."}}
}

func showProject(t *testing.T, j *job.Job) string {
	t.Helper()
	dir := t.TempDir()
	writeFile(t, filepath.Join(dir, "config", "master_cv.yaml"), showResume, 0o600)
	writeFile(t, filepath.Join(dir, "config", "profile_rules.yaml"),
		"freshness: {same_day_only: true}\nstack_rules: {must_have_any: [\"Swift\"]}\nignored_gaps: [\"WebSockets\"]\n", 0o600)
	store, err := db.Open(t.Context(), filepath.Join(dir, "data", "jobs.db"))
	if err != nil {
		t.Fatal(err)
	}
	defer store.Close()
	if err := store.InsertJob(t.Context(), j); err != nil {
		t.Fatal(err)
	}
	return dir
}

func showJob(t *testing.T, dir string) (details jobDetails, out string) {
	t.Helper()
	out, _, err := runInput(t, dir, "", "jobs", "show", "1", "--json")
	if err != nil {
		t.Fatal(err)
	}
	if err := json.Unmarshal([]byte(out), &details); err != nil {
		t.Fatal(err)
	}
	return details, out
}

func TestJobsShowGolden(t *testing.T) {
	_, out := showJob(t, showProject(t, jobToShow()))
	golden(t, "job.golden.json", []byte(out))
}

func TestJobsShowText(t *testing.T) {
	out, _, err := runInput(t, showProject(t, jobToShow()), "", "jobs", "show", "1")
	if err != nil {
		t.Fatal(err)
	}
	const want = `#1 iOS Engineer, Payments at Kite Freight
Workplace: remote, in Remote / Americas
Salary: US$ 130,000 - US$ 160,000 per year
You have: SwiftUI, Swift, Automated tests, In-app purchases
Missing: Kotlin, GraphQL
Auditor: Strong Swift and payments, no Kotlin.

You will own payments in our iOS app, from the cart to the receipt.

What we expect

- Solid Swift & SwiftUI
- Some StoreKit, and XCTest
- Three years with Kotlin

We work remotely across the Americas.
`
	if out != want {
		t.Errorf("jobs show 1:\n%s\nwant:\n%s", out, want)
	}
}

func TestJobsShowSalary(t *testing.T) {
	for text, want := range map[string]*jobSalary{
		"":                                  nil,
		"Competitive":                       {Text: "Competitive"},
		"R$ 15 mil - 18 mil":                {"R$ 15 mil - 18 mil", "BRL", 15000, 18000, "month"},
		"Up to $60/hr":                      {"Up to $60/hr", "USD", 0, 60, "hour"},
		"From €60,000":                      {"From €60,000", "EUR", 60000, 0, "year"},
		"$100,000 per year or $50 per hour": {Text: "$100,000 per year or $50 per hour"},
	} {
		j := jobToShow()
		j.Salary = text
		details, out := showJob(t, showProject(t, j))
		switch got := details.Salary; {
		case want == nil:
			if got != nil || !strings.Contains(out, `"salary": null`) {
				t.Errorf("%q: %s", text, out)
			}
		case got == nil || *got != *want:
			t.Errorf("%q: %+v, want %+v", text, got, want)
		}
	}
	j := jobToShow()
	j.Salary, j.DescriptionHTML, j.Description = "", "", "We build apps.\n\nSalary: $90,000 - $110,000 per year\n\nJoin us."
	details, _ := showJob(t, showProject(t, j))
	if want := (jobSalary{"$90,000 - $110,000 per year", "USD", 90000, 110000, "year"}); details.Salary == nil || *details.Salary != want {
		t.Errorf("the salary written in the text = %+v, want %+v", details.Salary, want)
	}
}

func TestJobsShowWithLittleToShow(t *testing.T) {
	j := &job.Job{Status: job.StatusNew, Posting: job.Posting{Company: "Umbu", Title: "Android Developer"}}
	for name, prepare := range map[string]func(dir string){
		"a job without details": func(string) {},
		"no resume and no rules": func(dir string) {
			writeFile(t, filepath.Join(dir, "config", "master_cv.yaml"), "skills: [\n", 0o600)
			writeFile(t, filepath.Join(dir, "config", "profile_rules.yaml"), "made_up: 1\n", 0o600)
		},
	} {
		dir := showProject(t, j)
		prepare(dir)
		_, out := showJob(t, dir)
		fields := statusFields(t, []byte(out))
		skills := fields["skills"].(map[string]any)
		for key, list := range map[string]any{"locations": fields["locations"], "matched": skills["matched"], "missing": skills["missing"]} {
			if values, ok := list.([]any); !ok || len(values) > 0 {
				t.Errorf("%s: %s = %#v, want an empty list", name, key, list)
			}
		}
		if fields["workplace"] != "" || fields["description"] != "" || fields["summary"] != "" || fields["salary"] != nil {
			t.Errorf("%s: %s", name, out)
		}
	}
}

func TestJobsShowNeedsAJobThatExists(t *testing.T) {
	dir := showProject(t, jobToShow())
	for _, args := range [][]string{{"jobs", "show", "9", "--json"}, {"jobs", "show", "x"}, {"jobs", "show"}, {"jobs", "show", "1", "2"}} {
		if out, _, err := runInput(t, dir, "", args...); err == nil || out != "" {
			t.Errorf("%q printed %q, %v; want an error", args, out, err)
		}
	}
	if out, err := run(t, dir, "jobs", "--json"); err != nil || !strings.Contains(out, "Kite Freight") {
		t.Errorf("jobs without show = %s, %v", out, err)
	}
}
