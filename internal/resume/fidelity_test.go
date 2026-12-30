package resume

import (
	"context"
	"fmt"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/job"
	"github.com/httpepo/kalico/internal/matcher"
)

// fidelityCV has iOS skills first, then unrelated ones, a few aliases, a
// bullet about payments and medical exams, and published apps.
func fidelityCV() *config.MasterCV {
	return &config.MasterCV{
		Personal: config.Personal{Name: "Ana Souza", Email: "ana@souza.dev", Location: "Curitiba, Brazil"},
		Summary:  "iOS engineer at Globex, building Swift and SwiftUI apps.",
		Titles:   []string{"Senior iOS Engineer"},
		Skills: []config.Skill{{Name: "Swift"}, {Name: "SwiftUI"}, {Name: "UIKit"}, {Name: "watchOS"},
			{Name: "Swift Concurrency", Aliases: []string{"async/await"}}, {Name: "JSON", Aliases: []string{"Codable"}},
			{Name: "Swift Package Manager", Aliases: []string{"SPM"}}, {Name: "Kotlin"}, {Name: "Scala"}, {Name: "Akka"},
			{Name: "SketchBot"}, {Name: "Objective-C"}},
		Experience: []config.Experience{{Company: "Initech", Title: "Software Engineer", Bullets: []config.Bullet{
			{ID: "e0b0", Text: "Built Scala/Akka APIs for medical exams, lab results and payments."},
		}}},
		Projects: []config.Project{
			{Name: "Lantern: Harbor", Platforms: []string{"iOS"}, Summary: "A SwiftUI puzzle about lighthouses.",
				Skills: []string{"SwiftUI"}, URL: "https://apps.apple.com/app/lantern-harbor/id0000000001"},
			{Name: "Saltmarsh", Platforms: []string{"iOS"}, Summary: "Tide table for walkers.", Skills: []string{"SwiftUI"},
				URL: "https://apps.apple.com/app/saltmarsh/id0000000002"},
			{Name: "Paddle Log", Platforms: []string{"watchOS", "iOS"}, Summary: "Apple Watch log of canoe trips.",
				Skills: []string{"watchOS", "Objective-C"}, URL: "https://apps.apple.com/app/paddle-log/id0000000003"},
		},
	}
}

// The mobile posting asks for Swift, SwiftUI and Kotlin, and also
// names Jetpack Compose and Rust, which the CV does not list.
func mobileJob() *job.Job {
	return &job.Job{ID: 2041, Posting: job.Posting{Company: "Acme", Title: "Senior Mobile Platform Engineer",
		Requirements: "- Swift and SwiftUI on iOS\n- Kotlin and Jetpack Compose on Android\n- Rust is a plus"}}
}

func TestSkillsAreExactlyWhatTheJobAsks(t *testing.T) {
	c := fidelityCV()
	ont := matcher.NewOntology(c)
	sel := applyTo(c, ont, mobileJob(), nil)
	if got := strings.Join(sel.Skills, ","); got != "Swift,SwiftUI,Kotlin" {
		t.Errorf("skills = %s, want Swift,SwiftUI,Kotlin", got)
	}
	ordered := applyTo(c, ont, mobileJob(), &Tailoring{SkillsOrder: []string{"Kotlin", "Scala", "Rust", "Swift"}})
	if got := strings.Join(ordered.Skills, ","); got != "Kotlin,Swift,SwiftUI" {
		t.Errorf("skills in the model's order = %s, want Kotlin,Swift,SwiftUI", got)
	}
	notes := strings.Join(sel.Notes, " | ")
	if !strings.Contains(notes, "the job asks for") || !strings.Contains(notes, "Jetpack Compose") || !strings.Contains(notes, "Rust") {
		t.Errorf("missing skills not noted: %q", notes)
	}
}

func TestIgnoredGapsAreNotReportedMissing(t *testing.T) {
	c := fidelityCV()
	sel := tailor{cv: c, ont: matcher.NewOntology(c), ignored: []string{"Rust"}}.apply(mobileJob(), nil)
	if notes := strings.Join(sel.Notes, " | "); strings.Contains(notes, "Rust") || !strings.Contains(notes, "Jetpack Compose") {
		t.Errorf("notes = %q, want Jetpack Compose without Rust", notes)
	}
}

func TestTheJobDecidesHowManySkills(t *testing.T) {
	c := &config.MasterCV{Titles: []string{"iOS Engineer"}}
	for i := 1; i <= 60; i++ {
		c.Skills = append(c.Skills, config.Skill{Name: fmt.Sprintf("Toolkit%02d", i)})
	}
	ont := matcher.NewOntology(c)
	asks := func(n int) *job.Job {
		var names []string
		for i := 1; i <= n; i++ {
			names = append(names, fmt.Sprintf("Toolkit%02d", i))
		}
		return &job.Job{Posting: job.Posting{Title: "iOS Engineer", Requirements: strings.Join(names, ", ")}}
	}
	for _, n := range []int{50, 5} {
		if got := len(applyTo(c, ont, asks(n), nil).Skills); got != n {
			t.Errorf("job asking for %d skills the CV has: %d listed", n, got)
		}
	}
	none := applyTo(c, ont, &job.Job{Posting: job.Posting{Title: "Shop assistant", Requirements: "Friendly with customers"}}, nil)
	if len(none.Skills) != 0 || !strings.Contains(strings.Join(none.Notes, " | "), "names no skill of master_cv.yaml") {
		t.Errorf("job naming no CV skill: skills %v, notes %v", none.Skills, none.Notes)
	}
}

func TestSkillsShowTheJobsWording(t *testing.T) {
	c := fidelityCV()
	ont := matcher.NewOntology(c)
	j := &job.Job{Posting: job.Posting{Title: "iOS Engineer",
		Requirements: "- Swift with async/await\n- Codable models\n- Swift Package Manager"}}
	d := (&Builder{CV: c, Ontology: ont}).render(applyTo(c, ont, j, nil), j)
	for _, want := range []string{"Swift Concurrency (async/await)", "JSON (Codable)", "Swift Package Manager (SPM)"} {
		if !strings.Contains(strings.Join(d.Skills, ", "), want) {
			t.Errorf("skills %v lack %q", d.Skills, want)
		}
	}
}

func TestProjectsFollowTheJob(t *testing.T) {
	c := fidelityCV()
	ont := matcher.NewOntology(c)
	watch := &job.Job{Posting: job.Posting{Title: "watchOS Engineer", Requirements: "- watchOS and Swift"}}
	d := (&Builder{CV: c, Ontology: ont, MaxProjects: 2}).render(applyTo(c, ont, watch, nil), watch)
	if len(d.Projects) != 2 || d.Projects[0].Name != "Paddle Log" || d.Projects[0].URL == "" {
		t.Errorf("projects = %+v, want Paddle Log first and 2 projects", d.Projects)
	}
	proposed := &Tailoring{Projects: []string{"p1", "p9", "p1", "Lantern"}}
	d = (&Builder{CV: c, Ontology: ont, MaxProjects: 2}).render(applyTo(c, ont, watch, proposed), watch)
	if len(d.Projects) != 2 || d.Projects[0].Name != "Saltmarsh" || d.Projects[1].Name != "Paddle Log" {
		t.Errorf("projects = %+v, want the proposed Saltmarsh, then Paddle Log", d.Projects)
	}
	c.Projects = nil
	if d := (&Builder{CV: c, Ontology: ont, MaxProjects: 3}).render(applyTo(c, ont, watch, nil), watch); len(d.Projects) != 0 {
		t.Errorf("projects without any in the CV = %+v", d.Projects)
	}
}

func TestSummaryClaimsAreBackedByTheCV(t *testing.T) {
	c := fidelityCV()
	ont := matcher.NewOntology(c)
	if why := checkSummary(c, ont, "Experienced in building privacy‑centric, production‑grade mobile features."); !strings.Contains(why, "privacy") {
		t.Errorf("privacy claim accepted: %q", why)
	}
	if why := checkSummary(c, ont, "Built healthcare and payments APIs and Swift apps."); why != "" {
		t.Errorf("claims backed by the CV rejected: %q", why)
	}
	if why := checkSummary(c, ont, "Built reliable Swift apps."); !strings.Contains(why, "reliable") {
		t.Errorf("a quality the CV never mentions was accepted: %q", why)
	}
}

func TestKeywordsMissingFromThePDFText(t *testing.T) {
	got := missingKeywords("SKILLS\nSwift, SwiftUI, Swift Concurrency (async/await)", []string{"Swift", "Swift Concurrency (async/await)", "Kotlin"})
	if strings.Join(got, ",") != "Kotlin" {
		t.Errorf("missing keywords = %v, want Kotlin", got)
	}
}

func TestBuildPrintsProjectsAndRecordsNotesInTheVerdict(t *testing.T) {
	for _, bin := range []string{"typst", "pdftotext"} {
		if _, err := exec.LookPath(bin); err != nil {
			t.Skipf("%s not installed", bin)
		}
	}
	c := fidelityCV()
	c.Version = "cv-v2"
	b := &Builder{CV: c, Ontology: matcher.NewOntology(c), MaxProjects: 3, OutDir: t.TempDir(),
		TemplatePath: filepath.Join("..", "..", "config", "templates", "ats_resume.typ")}
	v := &matcher.Verdict{}
	path, err := b.Build(context.Background(), mobileJob(), v)
	if err != nil {
		t.Fatal(err)
	}
	out, err := exec.Command("pdftotext", path, "-").Output()
	if err != nil {
		t.Fatal(err)
	}
	text := string(out)
	for _, want := range []string{"PROJECTS", "Lantern: Harbor", "https://apps.apple.com/app/lantern-harbor/id0000000001", "Kotlin"} {
		if !strings.Contains(text, want) {
			t.Errorf("resume text lacks %q:\n%s", want, text)
		}
	}
	for _, unwanted := range []string{"Scala, ", "SketchBot"} {
		if strings.Contains(text, unwanted) {
			t.Errorf("resume lists %q, which the job does not ask for", unwanted)
		}
	}
	if notes := strings.Join(v.ResumeNotes, " | "); !strings.Contains(notes, "Jetpack Compose") {
		t.Errorf("verdict notes = %q", notes)
	}
	if v.ResumeCV != "cv-v2" {
		t.Errorf("verdict resume CV = %q, want the version of the CV the resume came from", v.ResumeCV)
	}
}

// applyTo tailors without ignored gaps.
func applyTo(cv *config.MasterCV, ont *matcher.Ontology, j *job.Job, t *Tailoring) Selection {
	return tailor{cv: cv, ont: ont}.apply(j, t)
}

// The resume may take the job's own title when the job
// involves iOS, cleaned by the model but never with words the job title lacks.
func TestTitleMayFollowAnIOSJob(t *testing.T) {
	c := fidelityCV()
	ont := matcher.NewOntology(c)
	canada := &job.Job{Posting: job.Posting{Title: "Software Engineer, iOS (Canada)", Requirements: "- Swift and iOS"}}
	android := &job.Job{Posting: job.Posting{Title: "Senior Android Engineer", Requirements: "- Kotlin and Jetpack Compose"}}
	cases := []struct {
		name     string
		j        *job.Job
		proposed string
		want     string
	}{
		{"the job's own title", mobileJob(), "Senior Mobile Platform Engineer", "Senior Mobile Platform Engineer"},
		{"cleaned of the location", canada, "Software Engineer, iOS", "Software Engineer, iOS"},
		{"a word the job title lacks", mobileJob(), "Staff Mobile Platform Engineer", "Senior iOS Engineer"},
		{"a job without iOS", android, "Senior Android Engineer", "Senior iOS Engineer"},
		{"an allowed title", android, "senior ios engineer", "Senior iOS Engineer"},
	}
	for _, tc := range cases {
		sel := applyTo(c, ont, tc.j, &Tailoring{Title: tc.proposed})
		if sel.Title != tc.want {
			t.Errorf("%s: title = %q, want %q (notes %v)", tc.name, sel.Title, tc.want, sel.Notes)
		}
	}
}

// A published app shows its publication month, not "– present", which would
// claim ongoing work.
func TestProjectDatesShowThePublicationMonth(t *testing.T) {
	c := fidelityCV()
	c.Projects = []config.Project{{Name: "Saltmarsh", Start: "Oct 2019", Summary: "Tide table for walkers.", Skills: []string{"SwiftUI"}},
		{Name: "Kite Fight", Start: "May 2018", End: "Jul 2018", Summary: "Board game for two.", Skills: []string{"Swift"}}}
	ont := matcher.NewOntology(c)
	j := &job.Job{Posting: job.Posting{Title: "iOS Engineer", Requirements: "- Swift and SwiftUI"}}
	d := (&Builder{CV: c, Ontology: ont}).render(applyTo(c, ont, j, nil), j)
	if len(d.Projects) != 2 || d.Projects[0].Dates != "Oct 2019" || d.Projects[1].Dates != "May 2018 – Jul 2018" {
		t.Errorf("project dates = %+v", d.Projects)
	}
}

func TestALanguageWithoutALevelIsPrintedAlone(t *testing.T) {
	c := fidelityCV()
	c.Languages = []config.Language{{Name: "Portuguese", Level: "Native"}, {Name: "Norwegian"}, {Name: "Greek", Level: " "}}
	d := (&Builder{CV: c}).render(Selection{}, &job.Job{})
	if got := strings.Join(d.Languages, ", "); got != "Portuguese (Native), Norwegian, Greek" {
		t.Errorf("languages = %q, want no empty parentheses", got)
	}
}

func TestAnEducationWithoutADegreeIsPrintedAlone(t *testing.T) {
	for _, bin := range []string{"typst", "pdftotext"} {
		if _, err := exec.LookPath(bin); err != nil {
			t.Skipf("%s not installed", bin)
		}
	}
	c := fidelityCV()
	c.Education = []config.Education{{Institution: "Open Course Platform", End: "2021"},
		{Institution: "Federal University of Nowhere", Degree: "B.Sc. in Computer Science"}}
	b := &Builder{CV: c, Ontology: matcher.NewOntology(c), OutDir: t.TempDir(),
		TemplatePath: filepath.Join("..", "..", "config", "templates", "ats_resume.typ")}
	path, err := b.Build(context.Background(), mobileJob(), &matcher.Verdict{})
	if err != nil {
		t.Fatal(err)
	}
	out, err := exec.Command("pdftotext", "-layout", path, "-").Output()
	if err != nil {
		t.Fatal(err)
	}
	text := string(out)
	for _, want := range []string{"\nOpen Course Platform", "\nB.Sc. in Computer Science — Federal University of Nowhere"} {
		if !strings.Contains(text, want) {
			t.Errorf("resume text lacks a line that starts with %q:\n%s", want[1:], text)
		}
	}
}
