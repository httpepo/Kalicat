package matcher

import (
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"regexp"
	"slices"
	"sort"
	"strings"
	"time"

	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/db"
	"github.com/httpepo/kalico/internal/job"
	"github.com/httpepo/kalico/internal/llm"
	"github.com/httpepo/kalico/internal/textutil"
)

// LLM is what the matcher needs from the local model server.
type LLM interface {
	TwoStepLLM
	Rerank(ctx context.Context, query string, docs []string) ([]float64, error)
}

// ResumeBuilder compiles the tailored resume of an approved job.
type ResumeBuilder interface {
	Build(ctx context.Context, j *job.Job, v *Verdict) (path string, err error)
}

// Matcher runs the four-stage funnel over NEW jobs.
type Matcher struct {
	Store       *db.Store
	CV          *config.MasterCV
	QA          *config.QAMemory
	Rules       *config.ProfileRules
	Settings    config.Matching
	Application config.Application
	LLM         LLM
	Resume      ResumeBuilder
	Log         *slog.Logger
	Ontology    *Ontology
}

// Result summarizes a run.
type Result struct {
	Considered, Duplicates, Stale, Gated, Rejected, NoChannel, Ranked int
	Audited, Queued, ReviewGeo, GapPartial, AuditRejected             int
	Reranked                                                          bool
	Capacity                                                          int
	Errors                                                            []string
	ReviewIDs                                                         []int64 // jobs sent to REVIEW_GEO in this run
}

type candidate struct {
	job      *job.Job
	tversky  float64
	coverage float64
	missing  []string
	score    float64
}

// Run executes the funnel. limit caps how many jobs are approved (queued)
// in this run; it is further capped by the remaining daily capacity.
func (m *Matcher) Run(ctx context.Context, limit int) (Result, error) {
	var res Result
	if m.Log == nil {
		m.Log = slog.Default()
	}
	if m.Ontology == nil {
		m.Ontology = NewOntology(m.CV)
	}
	// Stage 1: MinHash/LSH deduplication.
	merged, err := Dedup(ctx, m.Store, 7*24*time.Hour, m.Settings.DedupJaccard)
	if err != nil {
		return res, err
	}
	res.Duplicates = merged

	jobs, err := m.Store.JobsByStatus(ctx, job.StatusNew)
	if err != nil {
		return res, err
	}
	now := m.Store.Now()
	ideal := time.Duration(m.Rules.Freshness.IdealMaxAgeHours * float64(time.Hour))
	maxAge := time.Duration(m.Application.MaxAgeHours * float64(time.Hour))
	cand := CandidateSkills(m.Ontology, m.CV)

	// Stage 2: negative gate + Tversky + weighted must-have coverage. A job
	// sent again (FAILED requeued, REJECTED reopened) is matched whatever its
	// age, as in the pre-flight.
	var survivors []*candidate
	for _, j := range jobs {
		res.Considered++
		if !j.AgeExempt() && j.Age(now) > maxAge {
			res.Stale++
			if err := m.Store.SetStatus(ctx, j.ID, job.StatusSkippedRules, fmt.Sprintf("stale: older than %.0fh before matching", m.Application.MaxAgeHours)); err != nil {
				return res, err
			}
			continue
		}
		if why, gated := NegativeGate(m.Ontology, j, cand, m.Rules.StackRules.NegativeGate); gated {
			res.Gated++
			if err := m.Store.SetStatus(ctx, j.ID, job.StatusRejected, why); err != nil {
				return res, err
			}
			continue
		}
		if why, unmet := UnmetRequirement(j, m.CV); unmet {
			res.Gated++
			if err := m.Store.SetStatus(ctx, j.ID, job.StatusRejected, why); err != nil {
				return res, err
			}
			continue
		}
		req := Requirements(m.Ontology, j)
		m.dropIgnoredGaps(req)
		cov, missing := Coverage(cand, req)
		reqSet := map[string]bool{}
		for s := range req {
			reqSet[s] = true
		}
		tv := Tversky(cand, reqSet, m.Settings.TverskyAlpha, m.Settings.TverskyBeta)
		if cov < m.Settings.MinCoverage || (m.Settings.MinTversky > 0 && tv < m.Settings.MinTversky) {
			res.Rejected++
			why := lowCoverageReason(cov, m.Settings.MinCoverage, missing, tv)
			if err := m.Store.SetStatus(ctx, j.ID, job.StatusRejected, why); err != nil {
				return res, err
			}
			continue
		}
		// Only jobs the applicator can submit by itself go on (e-mail or a
		// whitelisted ATS form); auditing the others would waste the LLM.
		if ch, _, why := job.ApplyChannel(j); ch == "" {
			res.NoChannel++
			if err := m.Store.SetStatus(ctx, j.ID, job.StatusSkippedDomain, "no automatic application channel: "+why); err != nil {
				return res, err
			}
			continue
		}
		survivors = append(survivors, &candidate{job: j, tversky: tv, coverage: cov, missing: missing})
	}
	if len(survivors) == 0 {
		return res, nil
	}

	// Stage 3: BM25F ranks through RRF, boosted when fresh or, with an optional
	// salary_floor, when the pay reaches it.
	jobsOnly := make([]*job.Job, len(survivors))
	for i, c := range survivors {
		jobsOnly[i] = c.job
	}
	fused := RRF(m.Settings.RRFK, Ranks(BM25F(jobsOnly, append(m.CV.SkillNames(), m.CV.Titles...), m.Settings.BM25F)))
	for i, c := range survivors {
		c.score = fused[i]
		if c.job.Age(now) <= ideal {
			c.score *= m.Settings.FreshBoost
		}
		if m.preferredSalary(c.job) {
			c.score *= salaryBoost
		}
		if err := m.Store.SetScore(ctx, c.job.ID, c.score); err != nil {
			return res, err
		}
	}
	sort.SliceStable(survivors, func(a, b int) bool { return survivors[a].score > survivors[b].score })
	res.Ranked = len(survivors)

	// Stage 4: cross-encoder over the top N, then the LLM auditor.
	top := survivors[:min(len(survivors), m.Settings.RerankTop)]
	if reranked, err := m.rerank(ctx, m.profileQuery(), top); err == nil {
		top = reranked
		res.Reranked = true
	} else if !errors.Is(err, llm.ErrNoReranker) {
		m.Log.Warn("reranker failed, keeping RRF order", "err", err)
	}
	finalists := top[:min(len(top), m.Settings.Finalists)]

	capacity, err := m.capacity(ctx, limit)
	if err != nil {
		return res, err
	}
	res.Capacity = capacity
	if capacity <= 0 {
		m.Log.Info("daily capacity already queued; skipping the auditor", "finalists", len(finalists))
		return res, nil
	}
	auditor := &Auditor{LLM: m.LLM, CV: m.CV, QA: m.QA, Ontology: m.Ontology, MinConfidence: m.Settings.MinAuditConfidence,
		IgnoredGaps: m.Rules.IgnoredGaps}
	failures := 0
	for _, c := range finalists {
		if res.Queued >= capacity {
			break
		}
		if err := ctx.Err(); err != nil {
			return res, err
		}
		v, err := m.verdict(ctx, auditor, c)
		if err != nil {
			res.Errors = append(res.Errors, fmt.Sprintf("audit #%d: %v", c.job.ID, err))
			if failures++; failures >= 2 {
				return res, fmt.Errorf("auditor failing repeatedly (is oMLX running with %s?): %w", "the chat model", err)
			}
			continue
		}
		failures = 0
		res.Audited++
		status := StatusFor(v.Category)
		reason := orEmpty(v.Overridden, v.Summary)
		if status == job.StatusReviewGeo && m.appliesDespiteGeo(c.job) {
			status, reason = job.StatusQueued, geoReviewAppliedPrefix+reason
		}
		path := ""
		if status == job.StatusQueued {
			v.ResumeNotes = nil // a reused audit keeps no notes of an earlier resume
			if path, err = m.Resume.Build(ctx, c.job, v); err != nil {
				res.Errors = append(res.Errors, fmt.Sprintf("resume #%d: %v", c.job.ID, err))
				status, reason = job.StatusNew, "resume failed: "+err.Error()
			}
		}
		audit, _ := json.Marshal(v) // after the resume: it adds its tailoring notes
		if err := m.Store.SaveMatch(ctx, c.job.ID, db.MatchResult{Status: status, Reason: textutil.Truncate(reason, 500),
			Score: c.score, AuditCategory: v.Category, AuditJSON: string(audit), ResumePath: path}); err != nil {
			return res, err
		}
		switch status {
		case job.StatusQueued:
			res.Queued++
		case job.StatusReviewGeo:
			res.ReviewGeo++
			res.ReviewIDs = append(res.ReviewIDs, c.job.ID)
		case job.StatusGapPartial:
			res.GapPartial++
		case job.StatusRejected:
			res.AuditRejected++
		}
	}
	return res, nil
}

const salaryBoost = 1.25

func (m *Matcher) preferredSalary(j *job.Job) bool {
	s, ok := job.SalaryOf(&j.Posting)
	if !ok || m.Rules.SalaryFloor.IsRequired() {
		return false
	}
	floor, ok := m.Rules.SalaryFloor.For(j.Region, s.Currency)
	lo, hi := s.AnnualRange()
	return ok && max(lo, hi) >= floor
}

// dropIgnoredGaps removes from the required skills those of
// profile_rules.yaml ignored_gaps.
func (m *Matcher) dropIgnoredGaps(req map[string]float64) {
	for _, g := range m.Rules.IgnoredGaps {
		if canon, ok := m.Ontology.Canonical(g); ok {
			delete(req, canon)
		}
	}
}

// geoReviewAppliedPrefix starts the reason of a REVIEW_GEO verdict queued
// because the posting is in one of geo_review.apply_languages.
const geoReviewAppliedPrefix = "applied despite the location doubt, hoping for visa sponsorship: "

func (m *Matcher) appliesDespiteGeo(j *job.Job) bool {
	return j.Language != "" && slices.Contains(m.Rules.GeoReview.ApplyLanguages, j.Language)
}

// Reasons of the REJECTED jobs that master_cv.yaml decides: the negative gate,
// the must-have coverage and the unmet degree/certification requirements.
const (
	negativeGatePrefix = "negative gate: "
	lowCoveragePrefix  = "coverage "
)

// RejectedBySkills reports a job REJECTED by the negative gate or the
// coverage, which change with the skills in master_cv.yaml; the auditor's
// rejections (REJEITADA) do not.
func RejectedBySkills(j *job.Job) bool {
	return j.Status == job.StatusRejected && j.AuditCategory != Rejeitada &&
		(strings.HasPrefix(j.Reason, negativeGatePrefix) || strings.HasPrefix(j.Reason, lowCoveragePrefix) ||
			strings.HasPrefix(j.Reason, unmetRequirementPrefix))
}

func lowCoverageReason(coverage, minCoverage float64, missing []string, tversky float64) string {
	return fmt.Sprintf(lowCoveragePrefix+"%.0f%% < %.0f%% (missing %s); tversky %.2f", coverage*100, minCoverage*100,
		strings.Join(missing, ", "), tversky)
}

var lowCoverageMissing = regexp.MustCompile(`^` + lowCoveragePrefix + `\d+% < \d+% \(missing (.+)\); tversky [\d.]+$`)

func missingInReason(reason string) []string {
	m := lowCoverageMissing.FindStringSubmatch(reason)
	if m == nil {
		return nil
	}
	return strings.Split(m[1], ", ")
}

var gateMissing = regexp.MustCompile(`^` + negativeGatePrefix + `the (?:title requires|requirements demand) (.+)$`)

func Missing(j *job.Job, ont *Ontology, cv *config.MasterCV, ignoredGaps []string) []string {
	var v Verdict
	json.Unmarshal([]byte(j.AuditJSON), &v)
	said := slices.Concat(v.MissingSkills, v.Missing)
	if len(said) == 0 {
		said = missingInReason(j.Reason)
	}
	if gate := gateMissing.FindStringSubmatch(j.Reason); gate != nil {
		said = append(said, gate[1])
	}
	settled := map[string]bool{}
	if cv != nil {
		settled = CandidateSkills(ont, cv)
	}
	for _, g := range ignoredGaps {
		if canon, ok := ont.Canonical(g); ok {
			settled[canon] = true
		}
	}
	var missing []string
	for _, name := range said {
		if canon, ok := ont.Canonical(name); ok {
			name = canon
		}
		padded := textutil.Padded(name)
		_, ignored := textutil.ContainsAnyPhrase(padded, ignoredGaps)
		listed := slices.ContainsFunc(missing, func(m string) bool { return textutil.ContainsPhrase(textutil.Padded(m), name) })
		if strings.TrimSpace(padded) != "" && !settled[name] && !ignored && !listed {
			missing = append(missing, strings.TrimSpace(name))
		}
	}
	return missing
}

type MissingSkill struct {
	Name string
	Jobs int
}

const (
	minJobsMissingASkill = 2
	maxMissingSkills     = 5
)

func MissingSkills(decisions []db.Decision, cv *config.MasterCV, ignoredGaps []string) []MissingSkill {
	ont := NewOntology(cv)
	known := CandidateSkills(ont, cv)
	for _, g := range ignoredGaps {
		if canon, ok := ont.Canonical(g); ok {
			known[canon] = true
		}
	}
	jobs := map[string]int{}
	for _, d := range decisions {
		for _, name := range missingRequirements(d) {
			if !known[name] {
				jobs[name]++
			}
		}
	}
	var out []MissingSkill
	for name, n := range jobs {
		if n >= minJobsMissingASkill {
			out = append(out, MissingSkill{name, n})
		}
	}
	slices.SortFunc(out, func(a, b MissingSkill) int {
		return cmp.Or(cmp.Compare(b.Jobs, a.Jobs), strings.Compare(a.Name, b.Name))
	})
	return out[:min(maxMissingSkills, len(out))]
}

func missingRequirements(d db.Decision) []string {
	lowCoverage := d.Status == job.StatusRejected && d.AuditCategory != Rejeitada && strings.HasPrefix(d.Reason, lowCoveragePrefix)
	if !lowCoverage && d.Status != job.StatusGapPartial {
		return nil
	}
	var v Verdict
	if json.Unmarshal([]byte(d.AuditJSON), &v) == nil && len(v.Missing) > 0 {
		return v.Missing
	}
	return missingInReason(d.Reason)
}

// verdict reuses a stored ALTA_ADERENCIA audit (when only the resume failed
// before) or runs the auditor.
func (m *Matcher) verdict(ctx context.Context, a *Auditor, c *candidate) (*Verdict, error) {
	if c.job.AuditCategory == AltaAderencia && c.job.AuditJSON != "" {
		var v Verdict
		if json.Unmarshal([]byte(c.job.AuditJSON), &v) == nil {
			return &v, nil
		}
	}
	v, err := a.Audit(ctx, c.job)
	if err != nil {
		return nil, err
	}
	v.Tversky, v.Coverage, v.Missing = c.tversky, c.coverage, c.missing
	return v, nil
}

// capacity is how many more jobs may be queued today.
func (m *Matcher) capacity(ctx context.Context, limit int) (int, error) {
	loc := m.Rules.Freshness.Location()
	now := m.Store.Now().In(loc)
	midnight := time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, loc)
	submitted, err := m.Store.SubmittedSince(ctx, midnight)
	if err != nil {
		return 0, err
	}
	counts, err := m.Store.CountByStatus(ctx)
	if err != nil {
		return 0, err
	}
	free := m.Application.MaxPerDay - submitted - counts[job.StatusQueued]
	if limit > 0 && limit < free {
		free = limit
	}
	return free, nil
}

func (m *Matcher) profileQuery() string {
	p := m.CV.Personal
	return strings.Join([]string{p.Headline, strings.Join(m.CV.Titles, ", "), strings.Join(m.CV.SkillNames(), ", "), m.CV.Summary}, "\n")
}

func (m *Matcher) rerank(ctx context.Context, query string, top []*candidate) ([]*candidate, error) {
	docs := make([]string, len(top))
	for i, c := range top {
		docs[i] = textutil.Truncate(c.job.Title+"\n"+mustHaveText(c.job)+"\n"+c.job.Description, 1500)
	}
	scores, err := m.LLM.Rerank(ctx, query, docs)
	if err != nil {
		return nil, err
	}
	out := append([]*candidate(nil), top...)
	idx := map[*candidate]float64{}
	for i, c := range top {
		idx[c] = scores[i]
	}
	sort.SliceStable(out, func(a, b int) bool { return idx[out[a]] > idx[out[b]] })
	return out, nil
}
