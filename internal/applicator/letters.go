package applicator

import (
	"context"
	"encoding/json"
	"fmt"
	"regexp"
	"strings"

	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/job"
	"github.com/httpepo/kalico/internal/matcher"
	"github.com/httpepo/kalico/internal/textutil"
)

// Letter is a short application message (e-mail body or cover letter).
type Letter struct {
	Subject string `json:"subject"`
	Body    string `json:"body"`
}

var letterSchema = json.RawMessage(`{"type":"object","properties":{"subject":{"type":"string"},"body":{"type":"string"}},"required":["subject","body"]}`)

var addressRe = regexp.MustCompile(`(?i)@|https?://|www\.|linkedin\.com|github\.com`)

// Writer drafts letters with the local model and validates them; it falls
// back to a factual template when the model is unavailable or invents.
type Writer struct {
	LLM      matcher.TwoStepLLM
	CV       *config.MasterCV
	Ontology *matcher.Ontology
}

// Write drafts a letter for a job.
func (w *Writer) Write(ctx context.Context, j *job.Job) Letter {
	if w.LLM != nil {
		prompt := "CANDIDATE PROFILE:\n" + matcher.ProfileText(w.CV, nil) + "\nJOB:\nTitle: " + j.Title + "\nCompany: " + j.Company +
			"\nDescription:\n" + textutil.Truncate(j.Description, 3000) + `

Draft a short application e-mail (90 to 150 words, plain text, no placeholders, no markdown) from the candidate
to the hiring team, plus a subject line. Mention the role, two or three matching facts from the profile and that the
resume is attached. Use only facts from the profile. End the e-mail with these two lines, copied exactly:
` + w.signature()
		var l Letter
		system := "You write concise, truthful job application e-mails. Never invent experience, skills or numbers."
		_, err := w.LLM.TwoStep(ctx, system, prompt, letterSchema, &l)
		l.Body = strings.TrimSpace(l.Body)
		if err == nil && w.valid(l) {
			return l
		}
	}
	return w.template(j)
}

func (w *Writer) signature() string {
	p := w.CV.Personal
	if p.Links.LinkedIn == "" {
		return p.Name + "\n" + p.Email
	}
	return p.Name + "\n" + p.Email + " | " + p.Links.LinkedIn
}

func (w *Writer) valid(l Letter) bool {
	body, signed := strings.CutSuffix(l.Body, w.signature())
	if !signed || addressRe.MatchString(body) || l.Subject == "" || strings.TrimSpace(body) == "" || len([]rune(l.Body)) > 1500 ||
		strings.ContainsAny(body, "[]{}") {
		return false
	}
	cand := matcher.CandidateSkills(w.Ontology, w.CV)
	for s := range w.Ontology.Extract(l.Subject + "\n" + body) {
		if !cand[s] {
			return false
		}
	}
	return true
}

func (w *Writer) template(j *job.Job) Letter {
	p := w.CV.Personal
	jobSkills := w.Ontology.Set(j.Title + "\n" + j.Requirements + "\n" + j.Description)
	var matching []string
	for _, s := range w.CV.Skills {
		canon, ok := w.Ontology.Canonical(s.Name)
		if jobSkills[s.Name] || (ok && jobSkills[canon]) {
			matching = append(matching, s.Name)
		}
		if len(matching) == 5 {
			break
		}
	}
	if len(matching) == 0 {
		names := w.CV.SkillNames()
		matching = names[:min(4, len(names))]
	}
	var b strings.Builder
	fmt.Fprintf(&b, "Hello %s team,\n\n", j.Company)
	fmt.Fprintf(&b, "I'm %s, a %s based in %s, and I'd like to apply for the %s position.", p.Name, p.Headline, orDash(p.Location), j.Title)
	fmt.Fprintf(&b, " My recent work centers on %s.", strings.Join(matching, ", "))
	if len(w.CV.Experience) > 0 {
		e := w.CV.Experience[0]
		fmt.Fprintf(&b, " Currently I'm %s at %s.", e.Title, e.Company)
	}
	b.WriteString(" My resume is attached; I'd be glad to talk whenever it suits you.\n\nBest regards,\n" + w.signature())
	return Letter{Subject: fmt.Sprintf("Application: %s — %s", j.Title, p.Name), Body: b.String()}
}

func orDash(s string) string {
	if s == "" {
		return "—"
	}
	return s
}
