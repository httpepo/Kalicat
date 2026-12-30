package resume

import (
	"context"
	"encoding/json"
	"fmt"
	"maps"
	"regexp"
	"slices"
	"sort"
	"strings"

	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/job"
	"github.com/httpepo/kalico/internal/matcher"
	"github.com/httpepo/kalico/internal/textutil"
)

// Tailoring is the LLM's proposal for the resume. It only references content
// of master_cv.yaml: a title variant, skill names, project and bullet IDs. The
// summary and the reworded bullets are the only free text and are validated.
type Tailoring struct {
	Title       string            `json:"title"`
	Summary     []string          `json:"summary"`
	SkillsOrder []string          `json:"skills_order"`
	Projects    []string          `json:"projects"`
	Bullets     []RewordedBullet  `json:"bullets"`
	Refused     map[string]string `json:"-"`
}

func (tl tailor) schema() json.RawMessage {
	var bullets, projects []string
	for _, e := range tl.cv.Experience {
		for _, b := range e.Bullets {
			bullets = append(bullets, b.ID)
		}
	}
	for i := range tl.cv.Projects {
		projects = append(projects, projectID(i))
	}
	text := map[string]any{"type": "string"}
	properties := map[string]any{"title": text, "skills_order": map[string]any{"type": "array", "items": text},
		"summary": map[string]any{"type": "array", "maxItems": maxSentences, "items": text}}
	if len(projects) > 0 {
		properties["projects"] = map[string]any{"type": "array", "maxItems": tl.shownProjects(),
			"items": map[string]any{"type": "string", "enum": projects}}
	}
	if len(bullets) > 0 {
		properties["bullets"] = map[string]any{"type": "array", "items": object(map[string]any{
			"id": map[string]any{"type": "string", "enum": bullets}, "text": text})}
	}
	raw, _ := json.Marshal(object(properties))
	return raw
}

func object(properties map[string]any) map[string]any {
	return map[string]any{"type": "object", "properties": properties, "required": slices.Sorted(maps.Keys(properties))}
}

func (tl tailor) shownProjects() int {
	if tl.maxProjects > 0 {
		return min(tl.maxProjects, len(tl.cv.Projects))
	}
	return len(tl.cv.Projects)
}

const tailorSystem = `You tailor resumes for ATS systems without ever inventing anything. You may only choose a
title from the allowed list, reorder the listed skills, pick existing bullets by their IDs and reword them for the job,
and write a two-line summary, always using only facts present in the profile.`

// propose asks the model for a tailoring (two-step pattern).
func (tl tailor) propose(ctx context.Context, model matcher.TwoStepLLM, j *job.Job) (*Tailoring, error) {
	cv := tl.cv
	var b strings.Builder
	fmt.Fprintf(&b, "ALLOWED TITLES: %s\n", strings.Join(cv.Titles, " | "))
	fmt.Fprintf(&b, "SKILLS: %s\n", strings.Join(tl.requested(tl.jobSkills(j), nil), ", "))
	fmt.Fprintf(&b, "CURRENT SUMMARY: %s\n", strings.TrimSpace(cv.Summary))
	for i, e := range cv.Experience {
		fmt.Fprintf(&b, "EXPERIENCE %d: %s at %s\n", i, e.Title, e.Company)
		for _, bl := range e.Bullets {
			fmt.Fprintf(&b, "  [%s] %s\n", bl.ID, bl.Text)
		}
	}
	b.WriteString("PROJECTS:\n")
	for i, p := range cv.Projects {
		fmt.Fprintf(&b, "  [%s] %s (%s): %s\n", projectID(i), p.Name, strings.Join(p.Platforms, ", "), p.Summary)
	}
	prompt := b.String() + "\nJOB:\nTitle: " + j.Title + "\nCompany: " + j.Company + "\n" +
		textutil.Truncate(orEmpty(j.Description, j.Requirements), 6000) + fmt.Sprintf(`

Plan the tailoring in plain text, in this order:
1. What this team builds and the three things it will look for first in a resume. Be specific to this team, not to
   mobile jobs in general.
2. For each of the three, the bullets and projects above that prove it best (IDs).
3. The resume title: when the job is an iOS role, the job's own title without locations, teams or codes,
   using only words of the job title; otherwise, or when the job is in another language, the allowed title that fits best.
4. A summary of at most 320 characters in two or three short sentences, one per line: the best proof for the first thing this team
   looks for, then the best proof for the second thing, both from step 2, and the strongest credential if it still
   fits. Two different teams must never read the same summary. Use only facts above, with no new technologies,
   numbers, employers, results or qualities, and no people or teams led unless a bullet says so.
5. The skills ordered by relevance to the job (only names from SKILLS).
6. The %d projects closest to what this team builds, closest first (only IDs of PROJECTS).
7. For each experience, the bullets that matter most for this job, most relevant first (only IDs shown above, at most
   %d). After each ID write the bullet for this job in one sentence of at most 35 words: open with the fact that
   matters to this team, cut the facts that do not, keep a number with everything it counts, and state only what the
   bullet states.
   Example. Bullet: Built the checkout of a grocery app in UIKit with offline carts, Apple Pay and 300 unit tests.
   For a payments team: Added Apple Pay to the checkout of a grocery app, built in UIKit with 300 unit tests.
   For a reliability team: Kept carts working offline in the UIKit checkout of a grocery app, with 300 unit tests.
   Wrong: Built a scalable checkout to increase conversion. The bullet says neither scalable nor conversion.
Write the summary and the bullets in the language of the CURRENT SUMMARY, even when the job is in another language.`,
		tl.shownProjects(), maxBullets)
	var t Tailoring
	if _, err := model.TwoStep(ctx, tailorSystem, prompt, tl.schema(), &t); err != nil {
		return nil, err
	}
	return &t, nil
}

func orEmpty(v, def string) string {
	if strings.TrimSpace(v) == "" {
		return def
	}
	return v
}

// Selection is the validated tailoring applied to the master CV.
type Selection struct {
	Title    string
	Summary  string
	Skills   []string // the master CV skills the job asks for
	Projects []config.Project
	Bullets  [][]config.Bullet
	Notes    []string // what the validation corrected
}

var numberRe = regexp.MustCompile(`\d+(?:[.,]\d+)?`)

// tailor applies a model proposal to the master CV for one job.
type tailor struct {
	cv          *config.MasterCV
	ont         *matcher.Ontology
	ignored     []string // profile_rules.yaml ignored_gaps: never reported missing
	maxProjects int
}

// apply validates a proposal against master_cv.yaml. Anything that is not
// already in the CV is discarded and replaced by the original content.
func (tl tailor) apply(j *job.Job, t *Tailoring) Selection {
	cv, ont := tl.cv, tl.ont
	sel := Selection{Title: cv.Titles[0], Summary: strings.TrimSpace(cv.Summary)}
	jobSkills := tl.jobSkills(j)
	if t == nil {
		t = &Tailoring{}
		sel.Notes = append(sel.Notes, "deterministic tailoring (no model output)")
	}
	// Title: an allowed variant, or the job's own title when the job involves
	// iOS, cleaned but with no word the job title lacks.
	wanted := strings.TrimSpace(t.Title)
	allowed := false
	for _, title := range cv.Titles {
		if strings.EqualFold(wanted, title) {
			sel.Title, allowed = title, true
		}
	}
	switch {
	case wanted == "" || allowed:
	case tl.involvesIOS(jobSkills) && wordsWithin(wanted, j.Title) && len([]rune(wanted)) <= maxTitleRunes:
		sel.Title = wanted
	default:
		sel.Notes = append(sel.Notes, fmt.Sprintf("title %q is neither an allowed variant nor the title of an iOS job", wanted))
	}
	// Summary: at most ~2 lines, only technologies, numbers and domains present in the CV.
	var sentences []string
	for i, s := range t.Summary {
		why := checkSummary(cv, ont, s)
		if why == "" {
			why = t.Refused[sentenceID(i)]
		}
		if why == "" && summaryRunes(append(sentences, s)) > maxSummaryRunes {
			why = "longer than two lines"
		}
		if why == "" {
			sentences = append(sentences, oneLine(s))
		} else {
			sel.Notes = append(sel.Notes, "summary sentence rejected: "+why)
		}
	}
	if len(sentences) > 0 && len(sentences) >= min(2, len(t.Summary)) {
		sel.Summary = strings.Join(sentences, " ")
	}
	// Skills: exactly the CV skills the job asks for, however many.
	sel.Skills = tl.requested(jobSkills, t.SkillsOrder)
	if len(sel.Skills) == 0 {
		sel.Notes = append(sel.Notes, "the job names no skill of master_cv.yaml: the resume has no skills section")
	}
	if missing := tl.missing(jobSkills); len(missing) > 0 {
		sel.Notes = append(sel.Notes, "the job asks for "+strings.Join(missing, ", ")+", which master_cv.yaml does not list")
	}
	sel.Projects = tl.orderProjects(t.Projects, jobSkills)
	// Bullets: existing IDs of the same experience; at least three kept.
	for _, e := range cv.Experience {
		var chosen []config.Bullet
		used := map[string]bool{}
		for _, r := range t.Bullets {
			for _, bl := range e.Bullets {
				if bl.ID == r.ID && !used[r.ID] && len(chosen) < maxBullets {
					why := t.Refused[r.ID]
					if why == "" {
						why = tl.checkBullet(j, e, bl, r.Text)
					}
					if why == "" {
						bl.Text = strings.TrimSpace(r.Text)
					} else {
						sel.Notes = append(sel.Notes, "bullet "+bl.ID+" kept as written: "+why)
					}
					chosen = append(chosen, bl)
					used[r.ID] = true
				}
			}
		}
		if len(chosen) == 0 {
			chosen = rankBullets(e.Bullets, ont, jobSkills)
			if len(chosen) > maxBullets {
				chosen = chosen[:maxBullets]
			}
		}
		for _, bl := range e.Bullets {
			if len(chosen) >= min(3, len(e.Bullets)) {
				break
			}
			if !used[bl.ID] && !contains(chosen, bl.ID) {
				chosen = append(chosen, bl)
			}
		}
		sel.Bullets = append(sel.Bullets, chosen)
	}
	return sel
}

const (
	maxBullets      = 4
	maxSentences    = 3
	maxSummaryRunes = 330
)

func sentenceID(i int) string { return fmt.Sprintf("s%d", i) }

func summaryRunes(sentences []string) int { return len([]rune(strings.Join(sentences, " "))) }

func (tl tailor) jobSkills(j *job.Job) map[string]bool {
	return tl.ont.Set(j.Title + "\n" + j.Requirements + "\n" + j.Description)
}

// maxTitleRunes keeps a job title borrowed for the resume to one line.
const maxTitleRunes = 60

// iosSkills mark a job that involves iOS.
var iosSkills = []string{"iOS", "Swift", "SwiftUI", "UIKit", "Objective-C", "watchOS", "iPadOS", "visionOS"}

func (tl tailor) involvesIOS(jobSkills map[string]bool) bool {
	for _, name := range iosSkills {
		c := name
		if canon, ok := tl.ont.Canonical(name); ok {
			c = canon
		}
		if jobSkills[c] {
			return true
		}
	}
	return false
}

// wordsWithin reports that every word of title is a word of jobTitle.
func wordsWithin(title, jobTitle string) bool {
	words := map[string]bool{}
	for _, w := range strings.Fields(textutil.Normalize(jobTitle)) {
		words[w] = true
	}
	for _, w := range strings.Fields(textutil.Normalize(title)) {
		if !words[w] {
			return false
		}
	}
	return true
}

// requested returns the CV skills the job asks for (by name, alias or the
// ontology), in the proposed order first, then in master CV order.
func (tl tailor) requested(jobSkills map[string]bool, order []string) []string {
	asked := map[string]bool{}
	byName := map[string]string{}
	for _, s := range tl.cv.Skills {
		byName[strings.ToLower(s.Name)] = s.Name
		if jobSkills[s.Name] {
			asked[s.Name] = true
		}
		if c, ok := tl.ont.Canonical(s.Name); ok {
			if jobSkills[c] {
				asked[s.Name] = true
			}
			if _, taken := byName[strings.ToLower(c)]; !taken {
				byName[strings.ToLower(c)] = s.Name
			}
		}
		for _, a := range s.Aliases {
			byName[strings.ToLower(a)] = s.Name
		}
	}
	var out []string
	seen := map[string]bool{}
	for _, name := range order {
		if n, ok := byName[strings.ToLower(strings.TrimSpace(name))]; ok && asked[n] && !seen[n] {
			out = append(out, n)
			seen[n] = true
		}
	}
	for _, s := range tl.cv.Skills {
		if asked[s.Name] && !seen[s.Name] {
			out = append(out, s.Name)
			seen[s.Name] = true
		}
	}
	return out
}

// missing returns the job's skills the candidate does not have, apart from
// the ignored gaps, sorted.
func (tl tailor) missing(jobSkills map[string]bool) []string {
	have := matcher.CandidateSkills(tl.ont, tl.cv)
	ignored := map[string]bool{}
	for _, g := range tl.ignored {
		ignored[g] = true
		if c, ok := tl.ont.Canonical(g); ok {
			ignored[c] = true
		}
	}
	var out []string
	for s := range jobSkills {
		if !have[s] && !ignored[s] {
			out = append(out, s)
		}
	}
	sort.Strings(out)
	return out
}

func projectID(i int) string { return fmt.Sprintf("p%d", i) }

func (tl tailor) orderProjects(proposed []string, jobSkills map[string]bool) []config.Project {
	var out []config.Project
	used := map[string]bool{}
	for _, id := range proposed {
		for i, p := range tl.cv.Projects {
			if projectID(i) == id && !used[p.Name] {
				out = append(out, p)
				used[p.Name] = true
			}
		}
	}
	for _, p := range tl.rankProjects(jobSkills) {
		if !used[p.Name] {
			out = append(out, p)
		}
	}
	return out
}

// rankProjects orders the CV projects by how many of the job's skills they
// share (their skills, platforms and summary); ties keep the CV order.
func (tl tailor) rankProjects(jobSkills map[string]bool) []config.Project {
	scores := make([]int, len(tl.cv.Projects))
	for i, p := range tl.cv.Projects {
		hits := map[string]bool{}
		for _, s := range p.Skills {
			c := s
			if canon, ok := tl.ont.Canonical(s); ok {
				c = canon
			}
			if jobSkills[c] {
				hits[c] = true
			}
		}
		for s := range tl.ont.Extract(p.Summary + "\n" + strings.Join(p.Platforms, ", ")) {
			if jobSkills[s] {
				hits[s] = true
			}
		}
		scores[i] = len(hits)
	}
	order := make([]int, len(tl.cv.Projects))
	for i := range order {
		order[i] = i
	}
	sort.SliceStable(order, func(a, b int) bool { return scores[order[a]] > scores[order[b]] })
	out := make([]config.Project, len(order))
	for i, k := range order {
		out[i] = tl.cv.Projects[k]
	}
	return out
}

func contains(list []config.Bullet, id string) bool {
	for _, b := range list {
		if b.ID == id {
			return true
		}
	}
	return false
}

// checkSummary enforces the deterministic rules on the rewritten summary.
func checkSummary(cv *config.MasterCV, ont *matcher.Ontology, s string) string {
	if len([]rune(s)) > maxSummaryRunes {
		return "longer than two lines"
	}
	cand := matcher.CandidateSkills(ont, cv)
	for skill := range ont.Extract(s) {
		if !cand[skill] {
			return "mentions " + skill + ", which is not in master_cv.yaml"
		}
	}
	var corpus strings.Builder
	corpus.WriteString(cv.Summary)
	fmt.Fprintf(&corpus, " %d %s ", cv.Personal.YearsOfExperience, cvCorpus(cv))
	for _, e := range cv.Experience {
		corpus.WriteString(" " + e.Start + " " + e.End)
		for _, b := range e.Bullets {
			corpus.WriteString(" " + b.Text)
		}
	}
	for _, s := range cv.Skills {
		fmt.Fprintf(&corpus, " %g ", s.Years)
	}
	known := corpus.String()
	for _, n := range numberRe.FindAllString(s, -1) {
		if !strings.Contains(known, n) {
			return "uses the number " + n + ", which is not in master_cv.yaml"
		}
	}
	for _, e := range cv.Experience {
		for _, b := range e.Bullets {
			if cut, ok := partialCount(b.Text, s); ok {
				return "drops part of " + cut
			}
		}
	}
	if domain, ok := unbackedDomain(cvCorpus(cv), s); ok {
		return "claims " + domain + ", which is not in master_cv.yaml"
	}
	if word, ok := unbackedClaim(cvCorpus(cv), s); ok {
		return fmt.Sprintf("claims %q, which is not in master_cv.yaml", word)
	}
	return ""
}

// businessDomains group the words that claim a business domain. A summary
// may only claim the domains master_cv.yaml mentions: one summary
// (29/11/2026) borrowed "privacy-centric" from the employer.
var businessDomains = map[string][]string{
	"privacy":     {"privacy"},
	"finance":     {"fintech", "banking", "bank", "finance", "financial"},
	"payments":    {"payments", "payment"},
	"crypto":      {"crypto", "cryptocurrency", "blockchain", "web3"},
	"healthcare":  {"healthcare", "health", "medical", "hospital", "clinical"},
	"advertising": {"ads", "advertising", "adtech"},
	"e-commerce":  {"e commerce", "ecommerce", "marketplace", "retail"},
	"gaming":      {"gaming", "games", "game"},
	"security":    {"security", "cybersecurity"},
	"identity":    {"identity"},
	"insurance":   {"insurance", "insurtech"},
	"logistics":   {"logistics", "supply chain"},
}

// unbackedDomain returns the first business domain the text claims and the
// corpus never mentions.
func unbackedDomain(corpus, text string) (string, bool) {
	claim, corpus := textutil.Padded(text), textutil.Padded(corpus)
	names := make([]string, 0, len(businessDomains))
	for name := range businessDomains {
		names = append(names, name)
	}
	sort.Strings(names)
	for _, name := range names {
		if _, claimed := textutil.ContainsAnyPhrase(claim, businessDomains[name]); !claimed {
			continue
		}
		if _, backed := textutil.ContainsAnyPhrase(corpus, businessDomains[name]); !backed {
			return name, true
		}
	}
	return "", false
}

// cvCorpus is every fact master_cv.yaml states, as text.
func cvCorpus(cv *config.MasterCV) string {
	parts := []string{cv.Summary, cv.Personal.Headline}
	parts = append(parts, cv.Titles...)
	parts = append(parts, cv.Awards...)
	parts = append(parts, cv.Certifications...)
	for _, s := range cv.Skills {
		parts = append(parts, s.Name)
		parts = append(parts, s.Aliases...)
	}
	for _, e := range cv.Experience {
		parts = append(parts, e.Title, e.Company)
		for _, b := range e.Bullets {
			parts = append(parts, b.Text)
		}
	}
	for _, p := range cv.Projects {
		parts = append(parts, p.Name, p.Summary)
	}
	for _, v := range cv.Volunteering {
		parts = append(parts, v.Role, v.Organization)
	}
	for _, e := range cv.Education {
		parts = append(parts, e.Degree, e.Institution)
	}
	return strings.Join(parts, "\n")
}

// rankBullets orders bullets by how many job skills they mention.
func rankBullets(bullets []config.Bullet, ont *matcher.Ontology, jobSkills map[string]bool) []config.Bullet {
	score := func(b config.Bullet) int {
		n := 0
		for s := range ont.Extract(b.Text + " " + strings.Join(b.Skills, ", ")) {
			if jobSkills[s] {
				n++
			}
		}
		return n
	}
	out := append([]config.Bullet(nil), bullets...)
	sort.SliceStable(out, func(a, b int) bool { return score(out[a]) > score(out[b]) })
	return out
}
