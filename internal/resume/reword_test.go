package resume

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"testing"

	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/job"
	"github.com/httpepo/kalico/internal/llm"
	"github.com/httpepo/kalico/internal/matcher"
)

func rewordCV() *config.MasterCV {
	return &config.MasterCV{
		Summary: "iOS engineer shipping Swift apps.",
		Titles:  []string{"Senior iOS Engineer"},
		Skills:  []config.Skill{{Name: "Swift"}, {Name: "SwiftUI"}, {Name: "SwiftData"}, {Name: "Kotlin"}},
		Experience: []config.Experience{
			{Company: "Acme", Title: "Senior iOS Engineer", Bullets: []config.Bullet{
				{ID: "e0b0", Text: "Built the Acme iPhone app in SwiftUI, from the first sketch to the App Store."},
				{ID: "e0b1", Text: "Covered the app with 250+ tests on SwiftData, helping the backend team find 12 bugs.", Skills: []string{"Swift"}},
				{ID: "e0b2", Text: "Localized the app in Spanish and French."},
			}},
			{Company: "Globex", Title: "Mobile Engineer", Bullets: []config.Bullet{
				{ID: "e1b0", Text: "Led the Kotlin app of a scanner for a hospital."},
			}},
		},
		Projects: []config.Project{{Name: "Voyager", Summary: "Travel planner."}},
	}
}

func rewordJob() *job.Job {
	return &job.Job{Posting: job.Posting{Company: "Stripe", Title: "iOS Engineer", Description: "Swift and SwiftUI"}}
}

func TestRewordedBulletsStateOnlyWhatTheOriginalStates(t *testing.T) {
	c := rewordCV()
	ont := matcher.NewOntology(c)
	cases := map[string]struct {
		reworded RewordedBullet
		note     string
		refused  map[string]string
	}{
		"reordered and shortened":            {RewordedBullet{ID: "e0b1", Text: "Wrote 250+ SwiftData tests for the app, helping backend find 12 bugs."}, "", nil},
		"technology of the same position":    {RewordedBullet{ID: "e0b1", Text: "Tested the SwiftUI app with 250+ tests."}, "", nil},
		"another number":                     {RewordedBullet{ID: "e0b1", Text: "Covered the app with 500+ tests."}, "number 500", nil},
		"number of another bullet":           {RewordedBullet{ID: "e0b2", Text: "Localized the app in 12 languages."}, "number 12", nil},
		"scale in words":                     {RewordedBullet{ID: "e0b1", Text: "Covered the app with hundreds of tests."}, "hundreds", nil},
		"technology the position lacks":      {RewordedBullet{ID: "e0b1", Text: "Covered the Kotlin app with 250+ tests."}, "Kotlin", nil},
		"higher role":                        {RewordedBullet{ID: "e0b1", Text: "Led the backend team to find 12 bugs with 250+ tests."}, "led", nil},
		"domain of another position":         {RewordedBullet{ID: "e0b1", Text: "Covered the medical app with 250+ tests."}, "healthcare", nil},
		"the company of the job":             {RewordedBullet{ID: "e0b1", Text: "Covered the Stripe app with 250+ tests."}, "Stripe", nil},
		"another employer":                   {RewordedBullet{ID: "e0b1", Text: "Covered the Globex app with 250+ tests."}, "Globex", nil},
		"a project of the candidate":         {RewordedBullet{ID: "e0b1", Text: "Covered Voyager with 250+ tests."}, "Voyager", nil},
		"a claim only the review recognizes": {RewordedBullet{ID: "e0b1", Text: "Covered the app with 250+ tests on every build."}, "on every build", map[string]string{"e0b1": "adds \"on every build\""}},
		"a result of its own":                {RewordedBullet{ID: "e0b1", Text: "Covered the app with 250+ tests to ensure quality."}, "ensure", nil},
		"a quality of its own":               {RewordedBullet{ID: "e0b1", Text: "Covered the scalable app with 250+ tests."}, "scalable", nil},
		"endless text":                       {RewordedBullet{ID: "e0b1", Text: "Covered the app with 250+ tests" + strings.Repeat(" and tests", 40)}, "longer", nil},
		"nothing":                            {RewordedBullet{ID: "e0b1", Text: "  "}, "no new text", nil},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			sel := applyTo(c, ont, rewordJob(), &Tailoring{Bullets: []RewordedBullet{tc.reworded}, Refused: tc.refused})
			got, original := sel.Bullets[0][0], c.Experience[0].Bullets[1]
			if tc.reworded.ID == "e0b2" {
				original = c.Experience[0].Bullets[2]
			}
			notes := strings.Join(sel.Notes, " | ")
			if tc.note == "" {
				if got.Text != tc.reworded.Text || strings.Contains(notes, "kept as written") {
					t.Errorf("faithful text refused: %q (%s)", got.Text, notes)
				}
				return
			}
			if got.Text != original.Text || !strings.Contains(notes, "bullet "+original.ID+" kept as written") || !strings.Contains(notes, tc.note) {
				t.Errorf("text %q, notes %q; want the original and a note about %q", got.Text, notes, tc.note)
			}
		})
	}
	if c.Experience[0].Bullets[1].Text != rewordCV().Experience[0].Bullets[1].Text {
		t.Error("the master CV was changed")
	}
}

func checkSentence(c *config.MasterCV, id, text string) string {
	tl := tailor{cv: c, ont: matcher.NewOntology(c)}
	return tl.check(rewordJob(), tl.facts()[id], text)
}

func TestASummarySentenceSaysOnlyWhatItsFactSays(t *testing.T) {
	c := rewordCV()
	c.Summary = "iOS engineer shipping Swift apps, with 23 published apps."
	c.Experience[0].Bullets[2].Text = "Built the native iPhone map of the Acme app, with no outside mapping libraries."
	c.Experience[1].Bullets[0].Text = "Built the Globex scanner app for Android and iOS, without downtime."
	cases := map[string]struct {
		sentence RewordedBullet
		note     string
	}{
		"a bullet, reworded":                 {RewordedBullet{ID: "e0b0", Text: "Shipped the Acme iPhone app to the App Store in SwiftUI."}, ""},
		"a project":                          {RewordedBullet{ID: "p0", Text: "Built Voyager, a travel planner."}, ""},
		"the CV's own summary":               {RewordedBullet{ID: "cv", Text: "Swift engineer with 23 published apps."}, ""},
		"a whole negation":                   {RewordedBullet{ID: "e0b2", Text: "Built the Acme map with no outside mapping libraries."}, ""},
		"native, where the fact says it":     {RewordedBullet{ID: "e0b2", Text: "Built the native iPhone map of the Acme app."}, ""},
		"native, borrowed from another fact": {RewordedBullet{ID: "e1b0", Text: "Built the native Globex scanner app for Android and iOS."}, "native"},
		"a wider negation":                   {RewordedBullet{ID: "e0b2", Text: "Built the Acme map with no outside libraries."}, "no outside libraries"},
		"a negation of its own":              {RewordedBullet{ID: "e0b0", Text: "Built the Acme iPhone app without outside help."}, "without outside help"},
		"another negation of the same fact":  {RewordedBullet{ID: "e1b0", Text: "Built the Globex scanner app without bugs."}, "without bugs"},
		"using, in an experience":            {RewordedBullet{ID: "e0b0", Text: "Built the Acme iPhone app using SwiftUI."}, ""},
		"a product its author only used":     {RewordedBullet{ID: "p0", Text: "Used a travel planner in Voyager."}, "used"},
		"a product built with what it does":  {RewordedBullet{ID: "p0", Text: "Built Voyager using a travel planner."}, "using"},
		"a number of another fact":           {RewordedBullet{ID: "e0b0", Text: "Built the Acme iPhone app with 250+ tests."}, "number 250"},
		"another employer":                   {RewordedBullet{ID: "e0b0", Text: "Built the Acme and Globex apps in SwiftUI."}, "Globex"},
		"a fact that does not exist":         {RewordedBullet{ID: "e7b7", Text: "Built the Acme iPhone app."}, "e7b7"},
	}
	for name, tc := range cases {
		good := RewordedBullet{ID: "e0b0", Text: "Built the Acme iPhone app in SwiftUI."}
		sel := applyTo(c, matcher.NewOntology(c), rewordJob(), &Tailoring{Summary: []RewordedBullet{good, tc.sentence, good}})
		notes := strings.Join(sel.Notes, " | ")
		if accepted := strings.Contains(sel.Summary, tc.sentence.Text); accepted != (tc.note == "") || !strings.Contains(notes, tc.note) {
			t.Errorf("%s: summary %q, notes %q", name, sel.Summary, notes)
		}
	}
}

func TestRewordedTextIsPunctuatedLikeTheCV(t *testing.T) {
	c := rewordCV()
	c.Experience[0].Bullets[2].Text = "Localized the app in Spanish and French"
	reworded := []RewordedBullet{{ID: "e0b0", Text: "Built the Acme iPhone app in SwiftUI"}, {ID: "e0b2", Text: "Localized the app in French and Spanish."}}
	sel := applyTo(c, matcher.NewOntology(c), rewordJob(), &Tailoring{Summary: reworded, Bullets: reworded})
	if want := "Built the Acme iPhone app in SwiftUI. Localized the app in French and Spanish."; sel.Summary != want {
		t.Errorf("summary = %q, want %q", sel.Summary, want)
	}
	for i, want := range []string{"Built the Acme iPhone app in SwiftUI.", "Localized the app in French and Spanish"} {
		if got := sel.Bullets[0][i].Text; got != want {
			t.Errorf("bullet %d = %q, want %q", i, got, want)
		}
	}
}

func TestAtMostFourBulletsPerPosition(t *testing.T) {
	c := &config.MasterCV{Titles: []string{"iOS Engineer"}, Skills: []config.Skill{{Name: "Swift"}},
		Experience: []config.Experience{{Company: "Acme", Title: "iOS Engineer"}}}
	var proposed []RewordedBullet
	for _, id := range []string{"a", "b", "c", "d", "e", "f"} {
		c.Experience[0].Bullets = append(c.Experience[0].Bullets, config.Bullet{ID: id, Text: "Shipped feature " + id + "."})
		proposed = append(proposed, RewordedBullet{ID: id, Text: "Shipped feature " + id + "."})
	}
	ont := matcher.NewOntology(c)
	if got := bulletIDs(applyTo(c, ont, rewordJob(), &Tailoring{Bullets: proposed}).Bullets[0]); got != "a,b,c,d" {
		t.Errorf("proposed bullets = %s", got)
	}
	if got := bulletIDs(applyTo(c, ont, rewordJob(), nil).Bullets[0]); got != "a,b,c,d" {
		t.Errorf("bullets without a model = %s", got)
	}
}

type tailoringModel struct {
	tailoring, bullets, summary string
	reviewErr                   error
	prompts, schemas, reviews   []string
}

func (m *tailoringModel) TwoStep(_ context.Context, _, prompt string, schema json.RawMessage, out any) (string, error) {
	m.prompts, m.schemas = append(m.prompts, prompt), append(m.schemas, string(schema))
	return "", json.Unmarshal([]byte(m.tailoring), out)
}

func (m *tailoringModel) Chat(_ context.Context, r llm.ChatRequest) (string, error) {
	m.reviews = append(m.reviews, r.Prompt)
	if strings.Contains(r.Prompt, "[s0] LINE: ") {
		return m.summary, m.reviewErr
	}
	return m.bullets, m.reviewErr
}

func TestTheReviewDecidesWhatIsReworded(t *testing.T) {
	c := rewordCV()
	sentences := []string{"Swift engineer shipping iOS apps.", "Built the Acme iPhone app.", "Localized the app in Spanish."}
	whole := strings.Join(sentences, " ")
	proposed := []RewordedBullet{{ID: "cv", Text: sentences[0]}, {ID: "e0b0", Text: sentences[1]}, {ID: "e0b2", Text: sentences[2]}}
	reworded := []string{
		"Shipped the Acme iPhone app to the App Store in SwiftUI.",
		"Covered the app with 250+ tests, so the backend team saw more.",
		"Localized the app in French and Spanish.",
	}
	tailoring, _ := json.Marshal(Tailoring{Title: "Senior iOS Engineer", Summary: proposed, Bullets: []RewordedBullet{
		{ID: "e0b0", Text: reworded[0]}, {ID: "e0b1", Text: reworded[1]}, {ID: "e0b2", Text: reworded[2]},
		{ID: "e0b0", Text: "Shipped the app and the text nobody compares."}}})
	original := []string{c.Experience[0].Bullets[0].Text, c.Experience[0].Bullets[1].Text, c.Experience[0].Bullets[2].Text}
	const bullets, summary = "[e0b0] nothing\n[e0b1]\nNothing.\n[e0b2] \"nothing\"", "[s0] nothing\n[s1] nothing nothing\n[s2] nothing"
	cases := map[string]struct {
		model   *tailoringModel
		summary string
		want    []string
		note    string
	}{
		"everything is faithful": {&tailoringModel{bullets: bullets, summary: summary}, whole, reworded, ""},
		"a bullet adds something": {&tailoringModel{bullets: "[e0b0] nothing\n[e0b1] \"so the backend team saw more\"\n[e0b2] nothing", summary: summary},
			whole, []string{reworded[0], original[1], reworded[2]}, `bullet e0b1 kept as written: adds "so the backend team saw more"`},
		"a sentence adds something": {&tailoringModel{bullets: bullets, summary: `[s0] nothing [s1] "Acme iPhone app" [s2] nothing`},
			sentences[0] + " " + sentences[2], reworded, `summary sentence rejected: adds "Acme iPhone app"`},
		"one good sentence is not a summary": {&tailoringModel{bullets: bullets, summary: `[s0] nothing [s1] "Acme" [s2] "Spanish"`},
			c.Summary, reworded, `summary sentence rejected: adds "Spanish"`},
		"a bullet was skipped": {&tailoringModel{bullets: "[e0b0] nothing [e0b2] nothing", summary: summary},
			whole, []string{reworded[0], original[1], reworded[2]}, "bullet e0b1 kept as written: not reviewed"},
		"only a longer ID was reviewed": {&tailoringModel{bullets: "[e0b0] nothing [e0b10] nothing [e0b2] nothing", summary: summary},
			whole, []string{original[0], original[1], reworded[2]}, "bullet e0b1 kept as written: not reviewed"},
		"an answer it was not asked for": {&tailoringModel{bullets: bullets, summary: "The lines look fine."},
			c.Summary, reworded, "summary sentence rejected: not reviewed"},
		"the review fails": {&tailoringModel{bullets: bullets, summary: summary, reviewErr: errors.New("down")},
			c.Summary, original, "summary sentence rejected: not reviewed"},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			tc.model.tailoring = string(tailoring)
			sel := (&Builder{CV: c, Ontology: matcher.NewOntology(c), LLM: tc.model}).tailored(context.Background(), rewordJob())
			if sel.Summary != tc.summary {
				t.Errorf("summary = %q, want %q (notes %v)", sel.Summary, tc.summary, sel.Notes)
			}
			for i, want := range tc.want {
				if got := sel.Bullets[0][i].Text; got != want {
					t.Errorf("bullet %d = %q, want %q (notes %v)", i, got, want, sel.Notes)
				}
			}
			if notes := strings.Join(sel.Notes, "\n"); !strings.Contains(notes, tc.note) || (tc.note == "" && notes != "") {
				t.Errorf("notes = %q, want %q", notes, tc.note)
			}
			if reviews := strings.Join(tc.model.reviews, ""); strings.Contains(reviews, "text nobody compares") {
				t.Error("a repeated bullet reached the review with another text")
			}
			last := tc.model.reviews[len(tc.model.reviews)-1]
			for i, source := range []string{c.Summary, "Acme: " + c.Experience[0].Bullets[0].Text, "Acme: " + c.Experience[0].Bullets[2].Text} {
				if lines := strings.Split(last, "\n"); !strings.Contains(lines[2*i], source) || lines[2*i+1] != "["+sentenceID(i)+"] LINE: "+sentences[i] {
					t.Errorf("sentence %d must be reviewed against its own fact:\n%s", i, last)
				}
			}
		})
	}
}

func TestTheSummaryFitsTwoLines(t *testing.T) {
	c := rewordCV()
	ont := matcher.NewOntology(c)
	sentence := "Built the Acme iPhone app in SwiftUI, " + strings.Repeat("from the first sketch to the App Store ", 3) + "again."
	sel := applyTo(c, ont, rewordJob(), &Tailoring{Summary: []RewordedBullet{{ID: "e0b0", Text: sentence}, {ID: "e0b0", Text: sentence},
		{ID: "e0b2", Text: "Localized the app in Spanish."}}})
	if want := sentence + " " + sentence; len([]rune(want)) > maxSummaryRunes || sel.Summary != want {
		t.Errorf("summary = %q (%d), want the two sentences that fit", sel.Summary, len([]rune(sel.Summary)))
	}
}

func TestTheModelOnlySeesAndAnswersWhatTheJobAndTheCVHave(t *testing.T) {
	c := rewordCV()
	model := &tailoringModel{tailoring: `{}`}
	(&Builder{CV: c, Ontology: matcher.NewOntology(c), LLM: model}).tailored(context.Background(), rewordJob())
	if !strings.Contains(model.prompts[0], "SKILLS: Swift, SwiftUI\n") {
		t.Errorf("the prompt must list only the skills the job asks for:\n%s", model.prompts[0])
	}
	for _, want := range []string{`"enum":["e0b0","e0b1","e0b2","e1b0"]`, `"enum":["p0"]`, `"enum":["cv","e0b0","e0b1","e0b2","e1b0","p0"]`} {
		if !strings.Contains(model.schemas[0], want) {
			t.Errorf("the schema must accept only the IDs of the CV, %s:\n%s", want, model.schemas[0])
		}
	}
	c.Projects, c.Experience = nil, nil
	(&Builder{CV: c, Ontology: matcher.NewOntology(c), LLM: model}).tailored(context.Background(), rewordJob())
	if last := model.schemas[len(model.schemas)-1]; strings.Contains(last, `"bullets"`) || strings.Contains(last, `"projects"`) {
		t.Errorf("a CV without bullets and projects needs a schema without them:\n%s", last)
	}
}

func TestANumberKeepsEverythingItCounts(t *testing.T) {
	c := &config.MasterCV{Titles: []string{"iOS Engineer"}, Skills: []config.Skill{{Name: "Swift"}},
		Summary: "iOS engineer.", Experience: []config.Experience{{Company: "Globex", Title: "iOS Engineer", Bullets: []config.Bullet{
			{ID: "e0b0", Text: "Led the apps of a scanner, funded by almost US$250k in grants and sales (1,200+ units)."},
			{ID: "e0b1", Text: "Covered the app with 250+ tests on stores and stubs, and wrote its docs."},
		}}}}
	ont := matcher.NewOntology(c)
	cases := map[string]struct {
		id, text string
		faithful bool
	}{
		"half of the sum":             {"e0b0", "Led the apps of a scanner, funded by almost US$250k in grants.", false},
		"the whole sum":               {"e0b0", "Led the apps of a scanner with almost US$250k in grants and sales.", true},
		"no number":                   {"e0b0", "Led the apps of a scanner funded by grants.", true},
		"half of what was tested":     {"e0b1", "Covered the app with 250+ tests on stores.", false},
		"the number without a detail": {"e0b1", "Covered the app with 250+ tests and wrote its docs.", true},
	}
	for name, tc := range cases {
		sel := applyTo(c, ont, rewordJob(), &Tailoring{Bullets: []RewordedBullet{{ID: tc.id, Text: tc.text}}})
		if got := sel.Bullets[0][0].Text == tc.text; got != tc.faithful {
			t.Errorf("%s: accepted = %v, want %v (notes %v)", name, got, tc.faithful, sel.Notes)
		}
	}
	if why := checkSentence(c, "e0b0", "Led the apps of a scanner behind US$250k in grants."); !strings.Contains(why, "250") {
		t.Errorf("half of a sum was accepted in the summary: %q", why)
	}
}

func TestLeadingPeopleMustBeInTheCV(t *testing.T) {
	c := rewordCV()
	const claim = "iOS engineer with experience leading mobile teams."
	if why := checkSentence(c, "e0b2", claim); !strings.Contains(why, "leading mobile teams") {
		t.Errorf("a CV that only leads an app backed %q: %q", claim, why)
	}
	c.Experience[0].Bullets[2].Text = "Led a team of engineers and localized the app."
	if why := checkSentence(c, "e0b2", claim); why != "" {
		t.Errorf("a claim the CV states was refused: %q", why)
	}
}
