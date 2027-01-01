package rules

import (
	"context"
	"fmt"
	"math"
	"slices"
	"strings"
	"time"

	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/geo"
	"github.com/httpepo/kalico/internal/job"
	"github.com/httpepo/kalico/internal/textutil"
)

// VisaLookup answers whether an employer has USCIS H-1B approvals.
type VisaLookup interface {
	VisaApprovals(ctx context.Context, company string) (approvals int, found bool, err error)
}

// LanguageDetector returns the ISO 639-1 codes of the languages a text may be
// in, the likeliest first (none when it cannot tell).
type LanguageDetector interface {
	Detect(text string) []string
}

// Engine evaluates profile_rules.yaml.
type Engine struct {
	Rules *config.ProfileRules
	Visa  VisaLookup
	Lang  LanguageDetector
	Now   func() time.Time
}

// Decision is the outcome of evaluating one posting.
type Decision struct {
	Accept    bool
	Reason    string // why it was rejected
	Region    string // label of the rule that accepted it
	Language  string
	Published time.Time // effective publication time
	Fresh     bool      // age <= ideal_max_age_hours (priority lane)
}

func reject(format string, args ...any) Decision {
	return Decision{Reason: fmt.Sprintf(format, args...)}
}

// StackRelevant is the cheap pre-filter: one of stack_rules.must_have_any
// appears in the title, tags or description. Irrelevant postings are not
// even stored.
func (e *Engine) StackRelevant(p *job.Posting) bool {
	padded := textutil.Padded(p.Title + " " + strings.Join(p.Tags, " ") + " " + p.Requirements + " " + p.Description)
	_, ok := textutil.ContainsAnyPhrase(padded, e.Rules.StackRules.MustHaveAny)
	return ok
}

// TitleCheck applies stack_rules.title_must_have_any / title_reject_any /
// title_keep_any to a job title and returns why it is out ("" = keep).
func (e *Engine) TitleCheck(title string) string {
	s := e.Rules.StackRules
	t := textutil.Padded(title)
	if len(s.TitleMustHaveAny) > 0 {
		if _, ok := textutil.ContainsAnyPhrase(t, s.TitleMustHaveAny); !ok {
			return "stack: the title mentions none of " + strings.Join(s.TitleMustHaveAny, ", ")
		}
	}
	if term, bad := textutil.ContainsAnyPhrase(t, s.TitleRejectAny); bad {
		if _, keep := textutil.ContainsAnyPhrase(t, s.TitleKeepAny); !keep {
			return fmt.Sprintf("stack: the title names %q", term)
		}
	}
	return ""
}

// Evaluate applies freshness, workplace/geography, language, visa and
// company-size rules to a posting first seen at firstSeen.
func (e *Engine) Evaluate(ctx context.Context, p *job.Posting, firstSeen time.Time) Decision {
	if why := e.stackCheck(p); why != "" {
		return reject("%s", why)
	}
	d := e.freshness(p, firstSeen)
	if d.Reason != "" {
		return d
	}
	return e.place(ctx, p, d)
}

// EvaluateIgnoringAge applies every rule of Evaluate but freshness: a FAILED
// job sent again after a fix keeps its chance however long the fix took.
func (e *Engine) EvaluateIgnoringAge(ctx context.Context, j *job.Job) Decision {
	if why := e.stackCheck(&j.Posting); why != "" {
		return reject("%s", why)
	}
	return e.place(ctx, &j.Posting, Decision{Language: j.Language})
}

// stackCheck returns why the stack and title rules turn a posting down ("" =
// keep).
func (e *Engine) stackCheck(p *job.Posting) string {
	if !e.StackRelevant(p) {
		return fmt.Sprintf("stack: none of %s mentioned", strings.Join(e.Rules.StackRules.MustHaveAny, ", "))
	}
	return e.TitleCheck(p.Title)
}

// place detects the language, then applies the workplace, geography, visa and
// company-size rules on top of d.
func (e *Engine) place(ctx context.Context, p *job.Posting, d Decision) Decision {
	if name, excluded := ExcludedCompany(e.Rules.ExcludedCompanies, p); excluded {
		d.Reason = ExcludedReason(name)
		return d
	}
	text := p.Title + "\n" + p.Requirements + "\n" + p.Description
	var langs []string
	if d.Language != "" {
		langs = []string{d.Language}
	} else if e.Lang != nil {
		langs = e.Lang.Detect(textutil.Truncate(text, 4000))
	}
	if len(langs) == 1 {
		d.Language = langs[0]
	}
	region, why := e.workplace(ctx, p, langs, text)
	if why == "" {
		why = e.salary(p, region)
	}
	if why != "" {
		d.Reason = why
		return d
	}
	d.Accept, d.Region = true, region
	return d
}

func ExcludedCompany(names []string, p *job.Posting) (string, bool) {
	padded := textutil.Padded(p.Company)
	company, slug := job.CompanyKey(p.Company), job.CompanyKey(p.CompanySlug)
	for _, name := range names {
		if key := job.CompanyKey(name); key == company || key == slug || textutil.ContainsPhrase(padded, name) {
			return name, true
		}
	}
	return "", false
}

func ExcludedReason(name string) string {
	return fmt.Sprintf("company: %q is in excluded_companies", name)
}

// salary rejects a posting whose annual pay never reaches salary_floor for
// its currency and workplace; postings without a readable salary pass, and so
// does every posting in a currency the floor is not required for.
func (e *Engine) salary(p *job.Posting, region string) string {
	s, ok := job.SalaryOf(p)
	if !ok || !e.Rules.SalaryFloor.IsRequiredFor(s.Currency) {
		return ""
	}
	floor, ok := e.Rules.SalaryFloor.For(region, s.Currency)
	if !ok {
		return ""
	}
	lo, hi := s.AnnualRange()
	if got := max(lo, hi); got < floor {
		return fmt.Sprintf("salary: %s %.0f/year is below the %s floor of %.0f/year", s.Currency, got, region, floor)
	}
	return ""
}

func (e *Engine) freshness(p *job.Posting, firstSeen time.Time) Decision {
	f := e.Rules.Freshness
	loc := f.Location()
	now := e.Now().In(loc)
	if firstSeen.IsZero() {
		firstSeen = now
	}
	pub := p.PublishedTime(firstSeen)
	d := Decision{Published: pub}
	today := dateOf(now)
	if p.DateOnly && !p.PublishedAt.IsZero() {
		// Day precision: the calendar date must be today, tolerating one day
		// of timezone difference; age then comes from first-seen.
		posted := time.Date(p.PublishedAt.Year(), p.PublishedAt.Month(), p.PublishedAt.Day(), 0, 0, 0, 0, loc)
		days := 1
		if !f.SameDayOnly && f.MaxAgeHours > 24 {
			days = int(math.Ceil(f.MaxAgeHours / 24))
		}
		if posted.Before(today.AddDate(0, 0, -days)) {
			return reject("freshness: posted on %s", posted.Format("2006-01-02"))
		}
	}
	if f.SameDayOnly && !dateOf(pub.In(loc)).Equal(today) {
		return reject("freshness: published %s, not today (%s)", pub.In(loc).Format("2006-01-02 15:04"), loc)
	}
	if f.MaxAgeHours > 0 && now.Sub(pub) > time.Duration(f.MaxAgeHours*float64(time.Hour)) {
		return reject("freshness: published %s, older than %gh", pub.In(loc).Format("2006-01-02 15:04"), f.MaxAgeHours)
	}
	age := now.Sub(pub)
	if age < 0 {
		age = 0
	}
	d.Fresh = age <= time.Duration(f.IdealMaxAgeHours*float64(time.Hour))
	return d
}

func dateOf(t time.Time) time.Time {
	return time.Date(t.Year(), t.Month(), t.Day(), 0, 0, 0, 0, t.Location())
}

// workplace returns the label of the accepting rule or a rejection reason.
func (e *Engine) workplace(ctx context.Context, p *job.Posting, langs []string, text string) (string, string) {
	locs := p.AllLocations()
	info := geo.Parse(locs, p.Countries)
	wp := p.Workplace
	if wp == job.WorkplaceUnknown {
		switch {
		case info.Remote || geo.HasRemoteWord(p.Title), namesOnlyCountries(locs):
			wp = job.Remote
		case !info.Unspecified():
			wp = job.OnSite
		case geo.HasRemoteWord(text):
			wp = job.Remote
		default:
			return "", "workplace: no location information"
		}
	}
	if wp == job.Remote {
		if info.Unspecified() {
			// "Remote - Lisbon" style titles carry the geography too.
			info = geo.Parse(append(locs, p.Title), p.Countries)
		}
		return e.remote(p, info, langs, text)
	}
	return e.onsite(ctx, p, info, text)
}

// inOnsiteEntry reports a job located in the city of the entry (not a
// homonymous city elsewhere), or anywhere in its country for a whole-country
// entry.
func inOnsiteEntry(city config.OnsiteCity, padded string, info geo.Info) bool {
	if city.WholeCountry() {
		return info.InCountry(city.Country)
	}
	if _, ok := textutil.ContainsAnyPhrase(padded, city.Names()); !ok {
		return false
	}
	return city.Country == "" || len(info.Countries) == 0 || info.InCountry(city.Country)
}

// namesOnlyCountries reports that the locations name a country but no city
// ("Brasil" next to an office label such as "VTEX"): nothing says the job is
// on-site, so the remote rules of that country decide.
func namesOnlyCountries(locs []string) bool {
	hasCountry := false
	for _, l := range locs {
		if geo.CountryCode(l) != "" {
			hasCountry = true
			continue
		}
		if !geo.Parse([]string{l}, nil).Unspecified() {
			return false
		}
	}
	return hasCountry
}

func (e *Engine) onsite(ctx context.Context, p *job.Posting, info geo.Info, text string) (string, string) {
	padded := textutil.Padded(strings.Join(p.AllLocations(), " ; "))
	for _, city := range e.Rules.WorkplaceRules.OnsiteOrHybrid.Allowed {
		if city.Disabled || !inOnsiteEntry(city, padded, info) {
			continue
		}
		label := "onsite:" + city.Label()
		if term, ok := blocked(termText(p.Title+"\n"+text), city.BlockTerms); ok && !offersSponsorship(text) {
			return "", fmt.Sprintf("%s: blocked term %q and the description offers no visa sponsorship", label, term)
		}
		if !city.RequireVisaSponsorship {
			return label, ""
		}
		if why := e.visa(ctx, p, city.VisaCheckMode, text); why != "" {
			return "", why
		}
		return label, ""
	}
	where := strings.Join(p.AllLocations(), " / ")
	if where == "" {
		where = "unknown location"
	}
	return "", fmt.Sprintf("onsite: %s is not an allowed city", where)
}

// Sponsorship phrases (documentation §2.1: "visa sponsorship", "relocation
// assistance", "H-1B/O-1"). Refusals win over everything else.
var (
	visaPositive = []string{"visa sponsorship", "sponsor visas", "sponsor your visa", "sponsorship available",
		"relocation assistance", "relocation support", "relocation package", "h 1b", "h1b", "o 1", "o1 visa",
		"visa support", "immigration support"}
	visaNegative = []string{"no visa sponsorship", "no sponsorship", "not sponsor", "unable to sponsor",
		"cannot sponsor", "can t sponsor", "can not sponsor", "do not sponsor", "does not sponsor",
		"will not sponsor", "won t sponsor", "not able to sponsor", "not offer visa", "not offer sponsorship",
		"without sponsorship", "sponsorship is not available", "sponsorship not available",
		"not eligible for sponsorship", "not provide sponsorship", "not provide visa", "no relocation",
		"not eligible for visa sponsorship", "not now or in the future require sponsorship", "not currently able to sponsor",
		"without the need for new visa sponsorship", "without the need for visa sponsorship", "without the need for sponsorship",
		"without visa sponsorship", "without current or future visa sponsorship", "without current or future sponsorship",
		"without future sponsorship", "without company sponsorship", "without employer sponsorship",
		"unable to offer visa sponsorship", "unable to offer sponsorship", "unable to provide visa sponsorship",
		"unable to provide sponsorship", "unable to provide relocation or visa sponsorship",
		"visa sponsorship is unavailable", "sponsorship will not be provided"}
)

func offersSponsorship(text string) bool {
	padded := textutil.Padded(text)
	if _, refused := textutil.ContainsAnyPhrase(padded, visaNegative); refused {
		return false
	}
	_, offered := textutil.ContainsAnyPhrase(padded, visaPositive)
	return offered
}

func (e *Engine) visa(ctx context.Context, p *job.Posting, mode, text string) string {
	padded := textutil.Padded(text)
	if phrase, refused := textutil.ContainsAnyPhrase(padded, visaNegative); refused {
		return fmt.Sprintf("visa: the description refuses sponsorship (%q)", phrase)
	}
	if mode == config.VisaRefusalOnly {
		return ""
	}
	if mode != config.VisaMentionOnly && e.Visa != nil {
		approvals, found, err := e.Visa.VisaApprovals(ctx, p.Company)
		if err == nil && found && approvals > 0 {
			return ""
		}
	}
	if mode != config.VisaUSCISOnly {
		if _, ok := textutil.ContainsAnyPhrase(padded, visaPositive); ok {
			return ""
		}
	}
	return fmt.Sprintf("visa: %s has no USCIS H-1B history and the description does not mention sponsorship", p.Company)
}

func (e *Engine) remote(p *job.Posting, info geo.Info, langs []string, text string) (string, string) {
	rules := e.Rules.WorkplaceRules.Remote.AllowedRegions
	padded := termText(p.Title + "\n" + text)
	var reasons []string
	for _, r := range rules {
		var in bool
		if r.Region != "" {
			in = info.InRegion(r.Region)
		} else {
			in = info.InCountry(r.Country)
		}
		if r.Disabled || !in {
			continue
		}
		if why := checkRegion(r, p, langs, padded); why != "" {
			reasons = append(reasons, why)
			continue
		}
		return r.Label(), ""
	}
	if len(reasons) > 0 {
		return "", strings.Join(reasons, "; ")
	}
	if info.Unspecified() {
		if !slices.ContainsFunc(rules, func(r config.RemoteRegion) bool { return !r.Disabled }) {
			return "", "remote: no region or country is allowed"
		}
		// Plain "Remote": accepted for the auditor to judge eligibility
		// (it may answer REVISAO_MANUAL_GEO), if the language and the block
		// terms of every remote rule allow it.
		if !anyAccepted(langs, []string{"en", "pt"}) {
			return "", fmt.Sprintf("remote: unspecified region and language %q", langs[0])
		}
		for _, r := range rules {
			if term, ok := blocked(padded, r.BlockTerms); ok {
				return "", fmt.Sprintf("remote: blocked term %q", term)
			}
		}
		return "remote:unspecified", ""
	}
	return "", fmt.Sprintf("remote: %s is outside the allowed regions", describe(info))
}

func checkRegion(r config.RemoteRegion, p *job.Posting, langs []string, padded string) string {
	if len(r.AllowedLanguages) > 0 && !anyAccepted(langs, r.AllowedLanguages) {
		return fmt.Sprintf("%s: language %q not in %v", r.Label(), langs[0], r.AllowedLanguages)
	}
	if term, ok := blocked(padded, r.BlockTerms); ok {
		return fmt.Sprintf("%s: blocked term %q", r.Label(), term)
	}
	if r.VisaCheckMode == config.VisaRefusalOnly {
		if phrase, refused := textutil.ContainsAnyPhrase(padded, visaNegative); refused {
			return fmt.Sprintf("%s: the description refuses sponsorship (%q)", r.Label(), phrase)
		}
	}
	if r.OnlyLargeCompanies && !largeCompany(p, r.LargeCompanyWhitelist) {
		return fmt.Sprintf("%s: %s is not in large_company_whitelist", r.Label(), p.Company)
	}
	return ""
}

func anyAccepted(langs, accepted []string) bool {
	return len(langs) == 0 || slices.ContainsFunc(accepted, func(l string) bool { return slices.Contains(langs, strings.ToLower(l)) })
}

// termText normalizes text for block-term matching: "U.S. citizens" ->
// "us citizen".
func termText(s string) string {
	s = strings.NewReplacer("U.S.A.", "USA", "U.S.", "US", "u.s.", "us").Replace(s)
	padded := textutil.Padded(s)
	return strings.ReplaceAll(padded, " citizens ", " citizen ")
}

// blocked matches block terms, also without their parenthetical part and
// without hyphens ("W-2 only (no C2C/contractor)" also matches "W2 only").
func blocked(padded string, terms []string) (string, bool) {
	for _, t := range terms {
		variants := []string{t}
		if i := strings.Index(t, "("); i > 0 {
			variants = append(variants, strings.TrimSpace(t[:i]))
		}
		for _, v := range append([]string(nil), variants...) {
			variants = append(variants, strings.ReplaceAll(v, "-", ""))
		}
		for _, v := range variants {
			if textutil.ContainsPhrase(padded, strings.ReplaceAll(termText(v), " citizens ", " citizen ")) {
				return t, true
			}
		}
	}
	return "", false
}

func largeCompany(p *job.Posting, whitelist []string) bool {
	key := job.CompanyKey(p.Company)
	slug := job.CompanyKey(p.CompanySlug)
	for _, w := range whitelist {
		wk := job.CompanyKey(w)
		if wk == "" {
			continue
		}
		if key == wk || strings.HasPrefix(key, wk) || slug == wk {
			return true
		}
	}
	return false
}

func describe(info geo.Info) string {
	var parts []string
	for c := range info.Countries {
		parts = append(parts, c)
	}
	for r := range info.Regions {
		parts = append(parts, r)
	}
	return strings.Join(textutil.UniqueSorted(parts), "/")
}
