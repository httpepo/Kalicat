package resume

import (
	"context"
	"errors"
	"fmt"
	"regexp"
	"slices"
	"strings"

	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/job"
	"github.com/httpepo/kalico/internal/llm"
	"github.com/httpepo/kalico/internal/textutil"
)

type RewordedBullet struct {
	ID   string `json:"id"`
	Text string `json:"text"`
}

var claimFamilies = [][]string{
	{"led", "lead", "leads", "leading", "leadership"},
	{"owned", "own", "owns", "owning", "ownership"},
	{"managed", "manage", "manages", "managing"},
	{"headed", "heading"},
	{"directed", "directing"},
	{"drove", "drive", "drives", "driven", "driving"},
	{"architected", "architecting"},
	{"mentored", "mentor", "mentoring"},
	{"spearheaded", "spearheading"},
	{"pioneered", "pioneering"},
	{"oversaw", "oversee", "overseeing"},
	{"founded", "founding", "founder"},
	{"solely", "sole", "single handedly"},
	{"expert", "expertise"},
	{"dozens"}, {"hundreds"},
	{"thousand", "thousands"},
	{"million", "millions"},
	{"billion", "billions"},
	{"ensure", "ensures", "ensured", "ensuring"},
	{"improve", "improves", "improved", "improving", "improvement", "improvements"},
	{"enhance", "enhances", "enhanced", "enhancing"},
	{"optimize", "optimizes", "optimized", "optimizing", "optimization"},
	{"increase", "increases", "increased", "increasing"},
	{"reduce", "reduces", "reduced", "reducing"},
	{"boost", "boosted", "boosting"},
	{"streamline", "streamlined", "streamlining"},
	{"scalable", "scalability", "scale", "scaled", "scaling"},
	{"reliable", "reliability"},
	{"robust", "robustness"},
	{"seamless", "seamlessly"},
	{"maintainable", "maintainability"},
	{"performant", "high performance"},
	{"high quality"},
	{"proven track record", "extensive"},
}

var leadsPeople = regexp.MustCompile(`\b(?:led|leads?|leading|managed?|manages|managing|headed|heading|directed|directing|supervised|supervising)` +
	`(?: \S+){0,3}? (?:teams?|squads?|engineers|developers|people|staff)\b`)

func unbackedClaim(corpus, text string) (string, bool) {
	claim, corpus := textutil.Padded(text), textutil.Padded(corpus)
	if led := leadsPeople.FindString(claim); led != "" && !leadsPeople.MatchString(corpus) {
		return led, true
	}
	for _, family := range claimFamilies {
		if word, ok := textutil.ContainsAnyPhrase(claim, family); ok {
			if _, backed := textutil.ContainsAnyPhrase(corpus, family); !backed {
				return word, true
			}
		}
	}
	return "", false
}

var clauseEnd = regexp.MustCompile(`[,;:.()]`)

func partialCount(original, text string) (string, bool) {
	counted := func(s string) map[string]string {
		after := map[string]string{}
		for _, at := range numberRe.FindAllStringIndex(s, -1) {
			after[s[at[0]:at[1]]] = textutil.Normalize(clauseEnd.Split(s[at[1]:], 2)[0])
		}
		return after
	}
	full := counted(original)
	for n, kept := range counted(text) {
		if dropped, ok := strings.CutPrefix(full[n], kept); ok && strings.HasPrefix(dropped, " and ") {
			return n + dropped, true
		}
	}
	return "", false
}

func (tl tailor) checkBullet(j *job.Job, e config.Experience, b config.Bullet, text string) string {
	if text = strings.TrimSpace(text); text == "" {
		return "no new text"
	}
	if n := len([]rune(text)); n > max(260, len([]rune(b.Text))*13/10) {
		return "longer than the original"
	}
	for _, n := range numberRe.FindAllString(text, -1) {
		if !slices.Contains(numberRe.FindAllString(b.Text, -1), n) {
			return "adds the number " + n
		}
	}
	if cut, ok := partialCount(b.Text, text); ok {
		return "drops part of " + cut
	}
	position := positionText(e)
	known := tl.ont.Set(position)
	for skill := range tl.ont.Extract(text) {
		if !known[skill] {
			return "adds " + skill
		}
	}
	if domain, ok := unbackedDomain(position, text); ok {
		return "adds the business domain " + domain
	}
	if word, ok := unbackedClaim(b.Text, text); ok {
		return fmt.Sprintf("claims %q", word)
	}
	names := []string{j.Company}
	for _, other := range tl.cv.Experience {
		names = append(names, other.Company)
	}
	for _, p := range tl.cv.Projects {
		names = append(names, p.Name)
	}
	for _, name := range names {
		if textutil.ContainsPhrase(textutil.Padded(text), name) && !textutil.ContainsPhrase(textutil.Padded(position), name) {
			return "names " + name
		}
	}
	return ""
}

func positionText(e config.Experience) string {
	parts := []string{e.Title, e.Company}
	for _, b := range e.Bullets {
		parts = append(parts, b.Text, strings.Join(b.Skills, ", "))
	}
	return strings.Join(parts, "\n")
}

const reviewSystem = `You check resume lines against their source. You report only what a line claims and its source does not say.`

type reviewedLine struct {
	id, source, text string
}

func (tl tailor) review(ctx context.Context, model Model, t *Tailoring) error {
	seen := map[string]bool{}
	t.Bullets = slices.DeleteFunc(t.Bullets, func(r RewordedBullet) bool {
		repeated := seen[r.ID]
		seen[r.ID] = true
		return repeated
	})
	var bullets []reviewedLine
	for _, r := range t.Bullets {
		if original, ok := tl.cv.Bullet(r.ID); ok {
			bullets = append(bullets, reviewedLine{r.ID, original.Text, r.Text})
		}
	}
	facts := *tl.cv
	facts.Skills = nil
	source := cvCorpus(&facts)
	var summary []reviewedLine
	for i, sentence := range t.Summary {
		summary = append(summary, reviewedLine{sentenceID(i), source, sentence})
	}
	t.Refused = map[string]string{}
	return errors.Join(t.compare(ctx, model, bullets), t.compare(ctx, model, summary))
}

func oneLine(s string) string { return strings.Join(strings.Fields(s), " ") }

func addsNothing(verdict string) bool {
	words := strings.Fields(textutil.Normalize(verdict))
	return len(words) > 0 && !slices.ContainsFunc(words, func(w string) bool { return w != "nothing" })
}

func (t *Tailoring) compare(ctx context.Context, model Model, lines []reviewedLine) error {
	if len(lines) == 0 {
		return nil
	}
	var b strings.Builder
	var ids []string
	source := ""
	for _, l := range lines {
		if l.source != source {
			source = l.source
			fmt.Fprintf(&b, "SOURCE: %s\n", oneLine(source))
		}
		fmt.Fprintf(&b, "[%s] LINE: %s\n", l.id, oneLine(l.text))
		ids = append(ids, "["+l.id+"]")
	}
	answer, err := model.Chat(ctx, llm.ChatRequest{System: reviewSystem, Prompt: b.String() + `
Compare each LINE with its SOURCE. Look for words of LINE that claim something SOURCE does not say: a purpose, a result,
a quality, a responsibility, an audience or a scope. Rewording, reordering and leaving details out are fine.
Write one line for every one of these IDs: ` + strings.Join(ids, " ") + `. After the ID write either the word nothing, or only the quoted
words that SOURCE does not back. Never copy the whole LINE.`})
	for _, l := range lines {
		_, verdict, reviewed := strings.Cut(answer, "["+l.id+"]")
		for _, next := range ids {
			verdict, _, _ = strings.Cut(verdict, next)
		}
		switch {
		case err != nil || !reviewed:
			t.Refused[l.id] = "not reviewed"
		case !addsNothing(verdict):
			t.Refused[l.id] = "adds " + textutil.Truncate(orEmpty(oneLine(verdict), "something"), 160)
		}
	}
	return err
}
