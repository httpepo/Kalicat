package rules

import (
	"context"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/job"
)

type fakeVisa map[string]int

func (f fakeVisa) VisaApprovals(_ context.Context, company string) (int, bool, error) {
	n, ok := f[job.CompanyKey(company)]
	return n, ok, nil
}

type fixedLang string

func (f fixedLang) Detect(string) []string {
	if f == "" {
		return nil
	}
	return []string{string(f)}
}

func engine(t *testing.T, lang string) (*Engine, time.Time) {
	t.Helper()
	r, err := config.LoadProfileRules(filepath.Join("..", "..", "config", "profile_rules.example.yaml"))
	if err != nil {
		t.Fatal(err)
	}
	now := time.Date(2026, 11, 26, 15, 0, 0, 0, r.Freshness.Location())
	return &Engine{Rules: r, Visa: fakeVisa{"stripe": 300}, Lang: fixedLang(lang), Now: func() time.Time { return now }}, now
}

func posting(title, loc string, wp job.Workplace, published time.Time) *job.Posting {
	return &job.Posting{Source: "test", Company: "Acme", Title: title, Location: loc, Workplace: wp,
		Description: "We build iOS apps in Swift and SwiftUI.", PublishedAt: published}
}

func TestEvaluate(t *testing.T) {
	ctx := context.Background()
	e, now := engine(t, "en")
	cases := []struct {
		name   string
		p      *job.Posting
		accept bool
		region string
		reason string
	}{
		{"remote europe", posting("Senior iOS Engineer", "Remote - Europe", job.Remote, now.Add(-time.Hour)), true, "remote:Europe", ""},
		{"remote portugal", posting("iOS Engineer", "Lisbon, Portugal", job.Remote, now.Add(-time.Hour)), true, "remote:Europe", ""},
		{"onsite curitiba", posting("iOS Dev", "Curitiba, PR", job.OnSite, now.Add(-time.Hour)), true, "onsite:Curitiba", ""},
		{"onsite berlin", posting("iOS Dev", "Berlin, Germany", job.OnSite, now.Add(-time.Hour)), false, "", "not an allowed city"},
		{"yesterday", posting("iOS Dev", "Remote - Europe", job.Remote, now.Add(-30*time.Hour)), false, "", "freshness"},
		{"stack", &job.Posting{Title: "Accountant", Location: "Remote", Workplace: job.Remote, Description: "Excel.", PublishedAt: now}, false, "", "stack"},
		{"plain remote", posting("iOS Engineer", "Remote", job.Remote, now.Add(-time.Hour)), true, "remote:unspecified", ""},
		{"worldwide", posting("iOS Engineer", "Anywhere", job.Remote, now.Add(-time.Hour)), true, "remote:Worldwide", ""},
		{"latam not allowed", posting("iOS Engineer", "Remote - LATAM", job.Remote, now.Add(-time.Hour)), false, "", "outside the allowed regions"},
	}
	for _, c := range cases {
		d := e.Evaluate(ctx, c.p, now)
		if d.Accept != c.accept || d.Region != c.region || (c.reason != "" && !strings.Contains(d.Reason, c.reason)) {
			t.Errorf("%s: got accept=%v region=%q reason=%q", c.name, d.Accept, d.Region, d.Reason)
		}
	}
}

func TestOnsiteBlockTermsUnlessSponsorshipOffered(t *testing.T) {
	ctx := context.Background()
	e, now := engine(t, "en")
	sf := func(extra string) *job.Posting {
		p := posting("iOS Engineer", "San Francisco, CA", job.OnSite, now.Add(-time.Hour))
		p.Company = "Stripe"
		p.Description += extra
		return p
	}
	if d := e.Evaluate(ctx, sf(""), now); !d.Accept {
		t.Fatalf("baseline San Francisco job must pass: %+v", d)
	}
	if d := e.Evaluate(ctx, sf(" An active Security Clearance is required."), now); d.Accept || !strings.Contains(d.Reason, "Security Clearance") {
		t.Errorf("clearance without sponsorship: %+v", d)
	}
	if d := e.Evaluate(ctx, sf(" Security Clearance required. Visa sponsorship available."), now); !d.Accept {
		t.Errorf("clearance with sponsorship offered must pass: %+v", d)
	}
}

func TestSalaryFloorByWorkplace(t *testing.T) {
	ctx := context.Background()
	e, now := engine(t, "en")
	withSalary := func(loc string, wp job.Workplace, salary string) *job.Posting {
		p := posting("iOS Engineer", loc, wp, now.Add(-time.Hour))
		p.Company, p.Salary = "Stripe", salary
		return p
	}
	cases := []struct {
		name   string
		p      *job.Posting
		accept bool
	}{
		{"remote euro below", withSalary("Remote - Europe", job.Remote, "€50K - €70K"), false},
		{"remote euro reaching the floor", withSalary("Remote - Europe", job.Remote, "€50K - €80K"), true},
		{"remote euro above", withSalary("Remote - Europe", job.Remote, "€75K - €90K"), true},
		{"remote dollar above", withSalary("Remote, US", job.Remote, "$80K - $120K"), true},
		{"remote dollar below", withSalary("Remote, US", job.Remote, "$50K - $70K"), false},
		{"onsite dollar below", withSalary("San Francisco, CA", job.OnSite, "$150K - $190K"), false},
		{"onsite dollar reaching the floor", withSalary("San Francisco, CA", job.OnSite, "$196,000 - $230,000"), true},
		{"onsite dollar ending at the floor", withSalary("San Francisco, CA", job.OnSite, "$150K - $200K"), true},
		{"onsite dollar above", withSalary("San Francisco, CA", job.OnSite, "$210K - $250K"), true},
		{"onsite start without an end", withSalary("San Francisco, CA", job.OnSite, "From $180K"), false},
		{"onsite end without a start", withSalary("San Francisco, CA", job.OnSite, "Up to $250K"), true},
		{"onsite single amount below", withSalary("San Francisco, CA", job.OnSite, "$180,000"), false},
		{"onsite hourly reaching the floor", withSalary("San Francisco, CA", job.OnSite, "$80 - $100 per hour"), true},
		{"pound has no floor", withSalary("Remote - Europe", job.Remote, "£40K - £50K"), true},
		{"no salary", withSalary("Remote - Europe", job.Remote, ""), true},
	}
	for _, c := range cases {
		d := e.Evaluate(ctx, c.p, now)
		if d.Accept != c.accept || (!c.accept && !strings.Contains(d.Reason, "salary")) {
			t.Errorf("%s: %+v", c.name, d)
		}
	}
}

func TestUSRemoteBlockTermsAndBrazil(t *testing.T) {
	ctx := context.Background()
	e, now := engine(t, "en")
	p := posting("iOS Engineer", "Remote, US", job.Remote, now.Add(-time.Hour))
	p.Description += " Applicants must be U.S. citizens only due to contract requirements."
	if d := e.Evaluate(ctx, p, now); d.Accept || !strings.Contains(d.Reason, "US Citizen Only") {
		t.Errorf("US citizen block: %+v", d)
	}
	p = posting("iOS Engineer", "Remote, US", job.Remote, now.Add(-time.Hour))
	p.Description += " W2 only, no contractors."
	if d := e.Evaluate(ctx, p, now); d.Accept {
		t.Errorf("W-2 block: %+v", d)
	}
	br := posting("Desenvolvedor iOS", "Remoto - Brasil", job.Remote, now.Add(-time.Hour))
	if d := e.Evaluate(ctx, br, now); d.Accept || !strings.Contains(d.Reason, "large_company_whitelist") {
		t.Errorf("small Brazilian company: %+v", d)
	}
	br.Company = "Nubank"
	if d := e.Evaluate(ctx, br, now); !d.Accept || d.Region != "remote:Brazil" {
		t.Errorf("Nubank: %+v", d)
	}
}

func TestADisabledPlaceAcceptsNothingAndStillGuards(t *testing.T) {
	e, now := engine(t, "en")
	remote, onsite := e.Rules.WorkplaceRules.Remote.AllowedRegions, e.Rules.WorkplaceRules.OnsiteOrHybrid.Allowed
	check := func(what, location string, wp job.Workplace, text string, accept bool) {
		t.Helper()
		p := posting("Senior iOS Engineer", location, wp, now.Add(-time.Hour))
		p.Company, p.Description = "Stripe", p.Description+" "+text
		if d := e.Evaluate(context.Background(), p, now); d.Accept != accept {
			t.Errorf("%s: %s %q accepted = %v (%s), want %v", what, location, text, d.Accept, d.Reason, accept)
		}
	}
	check("all on", "Remote - United States", job.Remote, "", true)
	check("all on", "Curitiba, Brazil", job.OnSite, "", true)
	for i, r := range remote {
		remote[i].Disabled = r.Country == "United States"
	}
	for i, c := range onsite {
		onsite[i].Disabled = c.City == "Curitiba"
	}
	check("one off", "Remote - United States", job.Remote, "", false)
	check("one off", "Curitiba, Brazil", job.OnSite, "", false)
	check("one off", "Remote", job.Remote, "", true)
	check("one off", "Remote", job.Remote, "W-2 only, no contractors.", false)
	for i := range remote {
		remote[i].Disabled = true
	}
	check("every remote place off", "Remote", job.Remote, "", false)
	check("every remote place off", "San Francisco, CA", job.OnSite, "", true)
}

func TestUnknownWorkplaceNamingOnlyACountryIsJudgedAsRemote(t *testing.T) {
	ctx := context.Background()
	e, now := engine(t, "pt")
	vtex := posting("iOS Software Engineer Sênior", "Brasil", job.WorkplaceUnknown, now.Add(-time.Hour))
	vtex.Company, vtex.Locations = "VTEX", []string{"VTEX "}
	if d := e.Evaluate(ctx, vtex, now); !d.Accept || d.Region != "remote:Brazil" {
		t.Errorf("country-only location: %+v", d)
	}
	small := posting("iOS Engineer", "Brasil", job.WorkplaceUnknown, now.Add(-time.Hour))
	if d := e.Evaluate(ctx, small, now); d.Accept || !strings.Contains(d.Reason, "large_company_whitelist") {
		t.Errorf("country-only location still follows the remote rules: %+v", d)
	}
	city := posting("iOS Engineer", "São Paulo, Brasil", job.WorkplaceUnknown, now.Add(-time.Hour))
	city.Company = "VTEX"
	if d := e.Evaluate(ctx, city, now); d.Accept || !strings.Contains(d.Reason, "not an allowed city") {
		t.Errorf("a city keeps the on-site rules: %+v", d)
	}
}

// Any city of the United States is accepted on-site.
func TestOnsiteCountryWithoutCityAcceptsAnyCity(t *testing.T) {
	ctx := context.Background()
	e, now := engine(t, "en")
	e.Rules.WorkplaceRules.OnsiteOrHybrid.Allowed = append(e.Rules.WorkplaceRules.OnsiteOrHybrid.Allowed,
		config.OnsiteCity{Country: "United States", BlockTerms: []string{"Security Clearance"}})
	seattle := posting("iOS Engineer", "Seattle, WA", job.OnSite, now.Add(-time.Hour))
	if d := e.Evaluate(ctx, seattle, now); !d.Accept || d.Region != "onsite:United States" {
		t.Errorf("Seattle: %+v", d)
	}
	cleared := posting("iOS Engineer", "Austin, TX", job.OnSite, now.Add(-time.Hour))
	cleared.Description += " Active Security Clearance required."
	if d := e.Evaluate(ctx, cleared, now); d.Accept || !strings.Contains(d.Reason, "Security Clearance") {
		t.Errorf("block terms still apply: %+v", d)
	}
	toronto := posting("iOS Engineer", "Toronto, Ontario, Canada", job.OnSite, now.Add(-time.Hour))
	if d := e.Evaluate(ctx, toronto, now); d.Accept {
		t.Errorf("another country passed: %+v", d)
	}
}

func TestOnsiteEntryNeedsCityOrCountry(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "profile_rules.yaml")
	src, err := os.ReadFile(filepath.Join("..", "..", "config", "profile_rules.example.yaml"))
	if err != nil {
		t.Fatal(err)
	}
	bad := strings.Replace(string(src), "    allowed:\n", "    allowed:\n      - require_visa_sponsorship: false\n", 1)
	if err := os.WriteFile(path, []byte(bad), 0o600); err != nil {
		t.Fatal(err)
	}
	if _, err := config.LoadProfileRules(path); err == nil || !strings.Contains(err.Error(), "city or a country") {
		t.Errorf("an entry without city and country loaded: %v", err)
	}
}

func TestLanguageRules(t *testing.T) {
	ctx := context.Background()
	e, now := engine(t, "de")
	if d := e.Evaluate(ctx, posting("iOS Entwickler", "Remote - Germany", job.Remote, now.Add(-time.Hour)), now); d.Accept {
		t.Errorf("German posting in Europe must be rejected: %+v", d)
	}
	e, _ = engine(t, "pt")
	if d := e.Evaluate(ctx, posting("Desenvolvedor iOS", "Remoto, Portugal", job.Remote, now.Add(-time.Hour)), now); !d.Accept || d.Region != "remote:Portugal" {
		t.Errorf("Portuguese posting in Portugal: %+v", d)
	}
}

func TestSanFranciscoVisa(t *testing.T) {
	ctx := context.Background()
	e, now := engine(t, "en")
	p := posting("iOS Engineer", "San Francisco, CA", job.OnSite, now.Add(-time.Hour))
	if d := e.Evaluate(ctx, p, now); d.Accept {
		t.Errorf("Acme without H-1B history: %+v", d)
	}
	p.Company = "Stripe, Inc."
	if d := e.Evaluate(ctx, p, now); !d.Accept || d.Region != "onsite:San Francisco" {
		t.Errorf("Stripe with H-1B history: %+v", d)
	}
	p.Company = "Acme"
	p.Description += " We offer visa sponsorship and relocation assistance."
	if d := e.Evaluate(ctx, p, now); !d.Accept {
		t.Errorf("JD mention: %+v", d)
	}
	p.Description = "iOS in Swift. Unfortunately we are unable to sponsor visas."
	p.Company = "Stripe"
	if d := e.Evaluate(ctx, p, now); d.Accept || !strings.Contains(d.Reason, "refuses") {
		t.Errorf("explicit refusal must win: %+v", d)
	}
}

func TestVisaRefusalOnlyMode(t *testing.T) {
	ctx := context.Background()
	e, now := engine(t, "en")
	e.Rules.WorkplaceRules.OnsiteOrHybrid.Allowed = []config.OnsiteCity{
		{Country: "Ireland", RequireVisaSponsorship: true, VisaCheckMode: config.VisaRefusalOnly, BlockTerms: []string{"Security Clearance"}}}
	cases := []struct {
		name, text string
		accept     bool
		reason     string
	}{
		{"nothing about visas", "", true, ""},
		{"work authorization without a refusal", " You must be authorized to work in Ireland.", true, ""},
		{"sponsorship offered", " Visa sponsorship available.", true, ""},
		{"sponsorship refused", " We are unable to sponsor visas.", false, "refuses sponsorship"},
		{"blocked term", " Security Clearance required.", false, "Security Clearance"},
	}
	for _, c := range cases {
		p := posting("iOS Engineer", "Dublin, Ireland", job.OnSite, now.Add(-time.Hour))
		p.Description += c.text
		if d := e.Evaluate(ctx, p, now); d.Accept != c.accept || !strings.Contains(d.Reason, c.reason) {
			t.Errorf("%s: %+v", c.name, d)
		}
	}
}

func TestSponsorshipRefusalsAsCompaniesWriteThem(t *testing.T) {
	ctx := context.Background()
	e, now := engine(t, "en")
	e.Rules.WorkplaceRules.OnsiteOrHybrid.Allowed = []config.OnsiteCity{
		{Country: "United States", RequireVisaSponsorship: true, VisaCheckMode: config.VisaRefusalOnly}}
	e.Rules.WorkplaceRules.Remote.AllowedRegions = []config.RemoteRegion{
		{Country: "United States", VisaCheckMode: config.VisaRefusalOnly}, {Region: "Worldwide"}}
	refusals := []string{
		"Applicants must have work authorization that does not now or in the future require sponsorship of a visa.",
		"You must be work authorized in the United States without the need for new visa sponsorship.",
		"This role is not eligible for visa sponsorship, including H-1B transfers.",
		"We're unable to offer visa sponsorship for this role.",
		"Please note we are unable to provide relocation or visa sponsorship for this position.",
		"Candidates must be able to work there without visa sponsorship or relocation assistance.",
		"Authorization to work in the United States without current or future visa sponsorship.",
		"Legally authorized to work on a continuing and permanent basis without company sponsorship.",
		"Must be authorized to work in the United States without future sponsorship needed.",
		"Work authorization is required - visa sponsorship is unavailable.",
		"Relocation assistance or visa sponsorship will not be provided for this role.",
		"We are not currently able to sponsor visas for fellows.",
		"The company will not sponsor individuals for H-1B CAP applications.",
	}
	open := []string{
		"",
		"You must be authorized to work in the United States.",
		"We do sponsor visas! However, we aren't able to successfully sponsor visas for every role and every candidate.",
		"We sponsor H1B, O1, EB1, L1. We can't guarantee sponsorship for every role.",
		"We do sponsor and take over sponsorship of employment visas for this role.",
		"Flexible time off, wellness resources, and company-sponsored team events.",
	}
	check := func(text, loc string, wp job.Workplace, accept bool) {
		t.Helper()
		p := posting("iOS Engineer", loc, wp, now.Add(-time.Hour))
		p.Description += " " + text
		if d := e.Evaluate(ctx, p, now); d.Accept != accept || (!accept && !strings.Contains(d.Reason, "refuses sponsorship")) {
			t.Errorf("%s %s: %q: %+v", wp, loc, text, d)
		}
	}
	for _, text := range refusals {
		check(text, "Austin, TX", job.OnSite, false)
		check(text, "Remote - US", job.Remote, false)
		check(text, "Anywhere", job.Remote, true)
	}
	for _, text := range open {
		check(text, "Austin, TX", job.OnSite, true)
		check(text, "Remote - US", job.Remote, true)
	}
}

func TestExcludedCompanies(t *testing.T) {
	ctx := context.Background()
	e, now := engine(t, "en")
	e.Rules.ExcludedCompanies = []string{"Acme", "Blue Harbor"}
	cases := []struct {
		company, slug string
		excluded      bool
	}{
		{"Acme", "", true},
		{"ACME S.A.", "", true},
		{"Banco Acme", "", true},
		{"Acme&Co", "", true},
		{"Acme Payments, Inc.", "", true},
		{"Blue Harbor Tecnologia Ltda", "", true},
		{"BlueHarbor", "", true},
		{"BH Holdings", "blue-harbor", true},
		{"Acmeware", "acmeware", false},
		{"Harbor Blue", "", false},
		{"Globex", "globex", false},
	}
	for _, c := range cases {
		p := posting("iOS Engineer", "Remote - Europe", job.Remote, now.Add(-time.Hour))
		p.Company, p.CompanySlug = c.company, c.slug
		for name, d := range map[string]Decision{"Evaluate": e.Evaluate(ctx, p, now), "EvaluateIgnoringAge": e.EvaluateIgnoringAge(ctx, &job.Job{Posting: *p})} {
			if d.Accept == c.excluded || (c.excluded && !strings.Contains(d.Reason, "excluded_companies")) {
				t.Errorf("%s %q (%s): %+v", name, c.company, c.slug, d)
			}
		}
	}
}

func TestOptionalSalaryFloorRejectsNothing(t *testing.T) {
	ctx := context.Background()
	e, now := engine(t, "en")
	p := posting("iOS Engineer", "Remote - Europe", job.Remote, now.Add(-time.Hour))
	p.Salary = "€30K - €40K"
	if d := e.Evaluate(ctx, p, now); d.Accept {
		t.Fatalf("a required floor must reject it: %+v", d)
	}
	optional := false
	e.Rules.SalaryFloor.Required = &optional
	if d := e.Evaluate(ctx, p, now); !d.Accept || d.Region != "remote:Europe" {
		t.Errorf("optional floor: %+v", d)
	}
}

func TestSalaryFloorRequiredForOneCurrency(t *testing.T) {
	ctx := context.Background()
	e, now := engine(t, "pt")
	optional := false
	e.Rules.SalaryFloor.Required, e.Rules.SalaryFloor.RequiredFor = &optional, []string{"BRL"}
	e.Rules.WorkplaceRules.Remote.AllowedRegions = []config.RemoteRegion{{Country: "Brazil"}, {Region: "Europe"}}
	cases := []struct {
		name, loc string
		wp        job.Workplace
		salary    string
		accept    bool
	}{
		{"below the floor", "Brasil", job.Remote, "R$ 8.000 - R$ 10.000", false},
		{"just below the floor", "Brasil", job.Remote, "R$ 12.999", false},
		{"at the floor", "Brasil", job.Remote, "R$ 13.000", true},
		{"only the top reaches the floor", "Brasil", job.Remote, "R$ 9.000 - R$ 14.000", true},
		{"no salary", "Brasil", job.Remote, "", true},
		{"on site, below the floor", "Curitiba, PR, Brasil", job.OnSite, "R$ 9.000", false},
		{"another currency, below its floor", "Remote - Europe", job.Remote, "€30K - €40K", true},
	}
	for _, c := range cases {
		p := posting("iOS Engineer", c.loc, c.wp, now.Add(-time.Hour))
		p.Salary = c.salary
		if d := e.Evaluate(ctx, p, now); d.Accept != c.accept || (!c.accept && !strings.Contains(d.Reason, "salary: BRL")) {
			t.Errorf("%s: %+v", c.name, d)
		}
	}
}

func TestFreshness(t *testing.T) {
	ctx := context.Background()
	e, now := engine(t, "en")
	fresh := e.Evaluate(ctx, posting("iOS", "Remote - Europe", job.Remote, now.Add(-2*time.Hour)), now)
	stale := e.Evaluate(ctx, posting("iOS", "Remote - Europe", job.Remote, now.Add(-6*time.Hour)), now)
	if !fresh.Fresh || stale.Fresh || !stale.Accept {
		t.Errorf("fresh=%+v stale=%+v", fresh, stale)
	}
	// date-only posting: dated today, first seen 30 minutes ago -> fresh
	p := posting("iOS", "Remote - Europe", job.Remote, time.Date(2026, 11, 26, 0, 0, 0, 0, time.UTC))
	p.DateOnly = true
	if d := e.Evaluate(ctx, p, now.Add(-30*time.Minute)); !d.Accept || !d.Fresh {
		t.Errorf("date-only today: %+v", d)
	}
	p.PublishedAt = time.Date(2026, 11, 20, 0, 0, 0, 0, time.UTC)
	if d := e.Evaluate(ctx, p, now); d.Accept {
		t.Errorf("date-only last week: %+v", d)
	}
}

// max_age_hours instead of same_day_only: boards that list postings a day
// late still pass, older ones do not.
func TestMaxAgeHours(t *testing.T) {
	ctx := context.Background()
	e, now := engine(t, "en")
	e.Rules.Freshness.SameDayOnly, e.Rules.Freshness.MaxAgeHours = false, 48
	if d := e.Evaluate(ctx, posting("iOS", "Remote - Europe", job.Remote, now.Add(-30*time.Hour)), now); !d.Accept || d.Fresh {
		t.Errorf("30h old within 48h: %+v", d)
	}
	if d := e.Evaluate(ctx, posting("iOS", "Remote - Europe", job.Remote, now.Add(-50*time.Hour)), now); d.Accept ||
		!strings.Contains(d.Reason, "older than 48h") {
		t.Errorf("50h old: %+v", d)
	}
	p := posting("iOS", "Remote - Europe", job.Remote, now.AddDate(0, 0, -2))
	p.DateOnly = true
	if d := e.Evaluate(ctx, p, now.Add(-time.Hour)); !d.Accept {
		t.Errorf("date-only two days ago, first seen an hour ago: %+v", d)
	}
}

// The title must be an iOS/mobile role: a description that merely mentions
// iOS does not make "Senior Android Engineer" or "Product Manager" one.
func TestTitleRules(t *testing.T) {
	ctx := context.Background()
	e, now := engine(t, "en")
	e.Rules.StackRules.TitleMustHaveAny = []string{"iOS", "Swift", "Mobile", "Flutter", "React Native"}
	e.Rules.StackRules.TitleRejectAny = []string{"Android", "Product Manager", "QA"}
	e.Rules.StackRules.TitleKeepAny = []string{"iOS", "Swift", "Cross-platform"}
	for title, keep := range map[string]bool{
		"Senior iOS Engineer":                   true,
		"Software Engineer, Mobile":             true,
		"Senior Mobile Engineer, (iOS/Android)": true,
		"Senior Android Engineer - AI Product":  false,
		"Senior Mobile Engineer (Android)":      false,
		"Senior Product Manager":                false,
		"Product Manager, Mobile":               false,
		"Mobile QA Engineer":                    false,
		"Senior Backend Engineer":               false,
	} {
		d := e.Evaluate(ctx, posting(title, "Remote - Europe", job.Remote, now.Add(-time.Hour)), now)
		if d.Accept != keep {
			t.Errorf("%q: accept=%v (%s), want %v", title, d.Accept, d.Reason, keep)
		}
	}
}

// A FAILED job sent again keeps its chance however long the fix took: every
// rule but the age still applies.
func TestEvaluateIgnoringAge(t *testing.T) {
	ctx := context.Background()
	e, now := engine(t, "en")
	e.Rules.StackRules.TitleMustHaveAny = []string{"iOS", "Swift", "Mobile"}
	e.Rules.StackRules.TitleRejectAny = []string{"Android"}
	lastMonth := now.AddDate(0, -1, 0)
	old := posting("Senior iOS Engineer", "Remote - Europe", job.Remote, lastMonth)
	if d := e.Evaluate(ctx, old, lastMonth); d.Accept || !strings.Contains(d.Reason, "freshness") {
		t.Fatalf("Evaluate keeps the age rule: %+v", d)
	}
	dateOnly := posting("Senior iOS Engineer", "Remote - Europe", job.Remote, lastMonth)
	dateOnly.DateOnly = true
	cases := []struct {
		name   string
		p      *job.Posting
		region string
		reason string
	}{
		{"a month old", old, "remote:Europe", ""},
		{"a month old, date only", dateOnly, "remote:Europe", ""},
		{"title", posting("Senior Android Engineer - AI Product", "Remote - Europe", job.Remote, lastMonth), "", "title"},
		{"city", posting("iOS Dev", "Berlin, Germany", job.OnSite, lastMonth), "", "not an allowed city"},
		{"stack", &job.Posting{Title: "Mobile Accountant", Location: "Remote", Workplace: job.Remote, Description: "Excel.",
			PublishedAt: lastMonth}, "", "stack"},
	}
	for _, c := range cases {
		d := e.EvaluateIgnoringAge(ctx, &job.Job{Posting: *c.p})
		if d.Accept != (c.reason == "") || d.Region != c.region || !strings.Contains(d.Reason, c.reason) {
			t.Errorf("%s: got accept=%v region=%q reason=%q", c.name, d.Accept, d.Region, d.Reason)
		}
	}
}

func TestALanguageReadBeforeIsNotReadAgain(t *testing.T) {
	e, now := engine(t, "en")
	old := *posting("Senior iOS Engineer", "Remote - Europe", job.Remote, now.AddDate(0, -1, 0))
	for lang, reason := range map[string]string{"en": "", "": "", "de": `language "de"`} {
		d := e.EvaluateIgnoringAge(t.Context(), &job.Job{Posting: old, Language: lang})
		if d.Accept != (reason == "") || !strings.Contains(d.Reason, reason) {
			t.Errorf("a job stored in %q: accept=%v reason=%q", lang, d.Accept, d.Reason)
		}
	}
}

func TestAPlaceTakesOnlyItsLanguages(t *testing.T) {
	e, now := engine(t, "")
	e.Lang = &Lingua{}
	texts := map[string]string{
		"bg": "Търсим разработчик на мобилни приложения. Изисквания: опит със Swift и SwiftUI, умение за работа в екип.",
		"el": "Αναζητούμε προγραμματιστή εφαρμογών για κινητά. Απαιτήσεις: εμπειρία σε Swift και SwiftUI, ομαδική εργασία.",
		"en": "We are looking for a developer of mobile apps. Requirements: experience with Swift and SwiftUI, teamwork.",
		"fi": "Etsimme kehittäjää mobiilisovellusten tekemiseen. Vaatimukset: kokemusta Swift- ja SwiftUI-kielistä, tiimityötaidot.",
		"ja": "モバイルアプリの開発者を募集しています。SwiftとSwiftUIの経験が必要です。",
		"ru": "Мы ищем разработчика мобильных приложений. Требования: опыт работы со Swift и SwiftUI, умение работать в команде.",
		"uk": "Ми шукаємо розробника мобільних застосунків. Вимоги: досвід роботи зі Swift та SwiftUI, вміння працювати в команді.",
	}
	for written, text := range texts {
		for wanted := range texts {
			e.Rules.WorkplaceRules.Remote.AllowedRegions = []config.RemoteRegion{{Region: "Europe", AllowedLanguages: []string{wanted}}}
			p := posting("iOS Developer", "Remote - Europe", job.Remote, now.Add(-time.Hour))
			p.Description = text
			d := e.Evaluate(t.Context(), p, now)
			if d.Accept != (written == wanted) || !d.Accept && !strings.Contains(d.Reason, "language") {
				t.Errorf("a posting in %q where only %q is accepted: accept=%v reason=%q", written, wanted, d.Accept, d.Reason)
			}
		}
	}
}

func TestALanguageCloseToAnotherIsStillNotEnglish(t *testing.T) {
	e, now := engine(t, "")
	e.Lang = &Lingua{}
	e.Rules.WorkplaceRules.Remote.AllowedRegions = []config.RemoteRegion{{Region: "Europe", AllowedLanguages: []string{"en"}}}
	for language, text := range map[string]string{
		"Norwegian": "Vi ser etter en utvikler av mobilapper. Krav: erfaring med Swift og SwiftUI, og du liker å jobbe hjemmefra i et lite team.",
		"Serbian":   "Tražimo programera mobilnih aplikacija. Uslovi: iskustvo u jezicima Swift i SwiftUI, rad na daljinu sa malim timom.",
	} {
		p := posting("iOS Developer", "Remote - Europe", job.Remote, now.Add(-time.Hour))
		p.Description = text
		if d := e.Evaluate(t.Context(), p, now); d.Accept {
			t.Errorf("a posting in %s passes where only English is accepted", language)
		}
	}
}

func TestAFewWordsMayBeInALanguageThatIsAccepted(t *testing.T) {
	e, now := engine(t, "")
	e.Lang = &Lingua{}
	e.Rules.WorkplaceRules.Remote.AllowedRegions = []config.RemoteRegion{{Region: "Europe", AllowedLanguages: []string{"en"}}}
	for _, title := range []string{"Swift Engineer", "iOS Developer", "Principal iOS Developer", "Software Engineer, iOS"} {
		p := posting(title, "Remote - Europe", job.Remote, now.Add(-time.Hour))
		p.Description = ""
		if d := e.Evaluate(t.Context(), p, now); !d.Accept {
			t.Errorf("a posting that says only %q is out: %s", title, d.Reason)
		}
	}
}

func TestLingua(t *testing.T) {
	var l Lingua
	if got := l.Detect("We are looking for a senior iOS engineer to join our mobile team and build great products."); !slices.Equal(got, []string{"en"}) {
		t.Errorf("english = %q", got)
	}
	if got := l.Detect("Estamos procurando uma pessoa desenvolvedora iOS para trabalhar com Swift no nosso time de produto."); !slices.Equal(got, []string{"pt"}) {
		t.Errorf("portuguese = %q", got)
	}
	if got := l.Detect(" 2026 - 2027 "); len(got) != 0 {
		t.Errorf("numbers alone = %q", got)
	}
}
