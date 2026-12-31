package cli

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"reflect"
	"slices"
	"strings"
	"testing"

	"github.com/httpepo/kalico/internal/config"
)

const (
	rulesFile    = "config/profile_rules.yaml"
	brazilsEntry = `      - country: "Brazil"
        only_large_companies: true                 # remote in Brazil: large companies only
        large_company_whitelist:
          - "nubank"
          - "mercadolivre"
          - "ifood"
          - "quintoandar"
          - "wellhub"
          - "vtex"
          - "stone"
          - "picpay"
          - "creditas"
          - "itau"
          - "btgpactual"
`
)

func rulesProject(t *testing.T, edit func(rules string) string) (dir, rules string) {
	t.Helper()
	dir = t.TempDir()
	example, err := os.ReadFile(filepath.Join(packageDir, "..", "..", "config", "profile_rules.example.yaml"))
	if err != nil {
		t.Fatal(err)
	}
	rules = edit(string(example))
	writeFile(t, filepath.Join(dir, "config", "profile_rules.example.yaml"), string(example), 0o600)
	writeFile(t, filepath.Join(dir, rulesFile), rules, 0o640)
	writeFile(t, filepath.Join(dir, "config", "master_cv.yaml"),
		"personal: {name: Ana Souza, email: ana@souza.test, city: Recife, country: Brazil}\nskills: [{name: Swift}]\n", 0o600)
	return dir, rules
}

func asIs(rules string) string { return rules }

func without(entry string) func(string) string {
	return func(rules string) string { return strings.Replace(rules, entry, "", 1) }
}

func showRules(t *testing.T, dir string) *rulesReport {
	t.Helper()
	out, _, err := runInput(t, dir, "", "rules", "show", "--json")
	if err != nil {
		t.Fatal(err)
	}
	var r rulesReport
	if err := json.Unmarshal([]byte(out), &r); err != nil {
		t.Fatal(err)
	}
	return &r
}

func setRules(t *testing.T, dir string, r *rulesReport) (string, error) {
	t.Helper()
	data, err := json.Marshal(r)
	if err != nil {
		t.Fatal(err)
	}
	out, _, err := runInput(t, dir, string(data), "rules", "set", "--json")
	return out, err
}

func (r *rulesReport) turn(t *testing.T, id string, on bool) {
	t.Helper()
	i := slices.IndexFunc(r.Places, func(p place) bool { return p.ID == id })
	if i < 0 {
		t.Fatalf("%s is not in %+v", id, r.Places)
	}
	r.Places[i].IsOn = on
}

func (r *rulesReport) pay(currency string, amount int) {
	for i, p := range r.MonthlySalary {
		if p.Currency == currency {
			r.MonthlySalary[i].Amount = amount
			return
		}
	}
	r.MonthlySalary = append(r.MonthlySalary, monthlyPay{Currency: currency, Amount: amount})
}

func (r *rulesReport) on() []string {
	var ids []string
	for _, p := range r.Places {
		if p.IsOn {
			ids = append(ids, p.ID)
		}
	}
	return ids
}

func TestRulesShowGolden(t *testing.T) {
	dir, _ := rulesProject(t, func(rules string) string {
		return strings.NewReplacer(`- region: "Europe"`, "- region: \"Europe\"\n        disabled: true",
			"  required: true\n  required_for: []\n", "  required: false\n  required_for: [\"BRL\"]\n").Replace(rules)
	})
	out, _, err := runInput(t, dir, "", "rules", "show", "--json")
	if err != nil {
		t.Fatal(err)
	}
	golden(t, "rules.golden.json", []byte(out))
}

func TestRulesShowText(t *testing.T) {
	dir, _ := rulesProject(t, asIs)
	out, _, err := runInput(t, dir, "", "rules", "show")
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{"Swift, iOS, SwiftUI", "Portugal", "Recife", "BRL 13000", "USD 6000 (16667 on-site)",
		"only the companies of its list", "only with visa sponsorship"} {
		if !strings.Contains(out, want) {
			t.Errorf("rules show lacks %q:\n%s", want, out)
		}
	}
}

func TestRulesSetWithWhatShowPrintsChangesNothing(t *testing.T) {
	dir, rules := rulesProject(t, func(rules string) string {
		return strings.Replace(rules, "    EUR: 72000     # EUR 6k/month", "    EUR: 100000     # not a whole number of euros a month\n    SEK: 1", 1)
	})
	path := filepath.Join(dir, rulesFile)
	before, err := os.Stat(path)
	if err != nil {
		t.Fatal(err)
	}
	shown, _, err := runInput(t, dir, "", "rules", "show", "--json")
	if err != nil {
		t.Fatal(err)
	}
	out, _, err := runInput(t, dir, shown, "rules", "set", "--json")
	if err != nil || out != shown {
		t.Errorf("set printed\n%s\nshow printed\n%s\n%v", out, shown, err)
	}
	after, err := os.Stat(path)
	if err != nil || !os.SameFile(before, after) || cvText(t, path) != rules || fileExists(filepath.Join(dir, "data")) {
		t.Errorf("something was written: %v", err)
	}
}

func TestRulesSetChangesOnlyWhatChanged(t *testing.T) {
	dir, rules := rulesProject(t, asIs)
	path := filepath.Join(dir, rulesFile)
	r := showRules(t, dir)
	r.Terms = []string{"Swift", "iOS", "visionOS"}
	r.turn(t, "remote:Portugal", false)
	r.turn(t, "onsite:Recife", true)
	r.pay("BRL", 10000)
	r.pay("USD", 7000)
	out, err := setRules(t, dir, r)
	if err != nil {
		t.Fatal(err)
	}
	want := strings.NewReplacer(
		`must_have_any: ["Swift", "iOS", "SwiftUI", "UIKit", "macOS", "watchOS"]`, `must_have_any: ["Swift", "iOS", "visionOS"]`,
		"      - country: \"Portugal\"\n        allowed_languages: [\"pt\", \"en\"]\n",
		"      - country: \"Portugal\"\n        allowed_languages: [\"pt\", \"en\"]\n        disabled: true\n",
		"BRL: 156000 ", "BRL: 120000 ",
		"USD: 72000 ", "USD: 84000 ",
		`        block_terms: ["US Citizen Only", "Security Clearance"]

  remote:`, `        block_terms: ["US Citizen Only", "Security Clearance"]
      - city: "Recife"
        country: "Brazil"

  remote:`).Replace(rules)
	if got := cvText(t, path); got != want {
		t.Errorf("profile_rules.yaml changed like this:\n%s", changedLines(want, got))
	}
	if info, err := os.Stat(path); err != nil || info.Mode().Perm() != 0o640 {
		t.Errorf("permissions = %v, %v; want 0640", info.Mode(), err)
	}
	copies, _ := filepath.Glob(filepath.Join(dir, "data", "config_history", "*"))
	if len(copies) != 1 || !strings.HasPrefix(filepath.Base(copies[0]), "profile_rules-") || cvText(t, copies[0]) != rules {
		t.Errorf("the previous rules are not in %v", copies)
	}
	if shown, _, err := runInput(t, dir, "", "rules", "show", "--json"); err != nil || shown != out {
		t.Errorf("set printed\n%s\nbut show prints\n%s\n%v", out, shown, err)
	}
	if got := showRules(t, dir).on(); slices.Contains(got, "remote:Portugal") || !slices.Contains(got, "onsite:Recife") {
		t.Errorf("places on = %v", got)
	}
	noSettingsDrafts(t, dir)
}

func TestRulesSetGivesAPlaceTheBestEntryItKnows(t *testing.T) {
	turnOn := func(t *testing.T, dir, id string) string {
		t.Helper()
		r := showRules(t, dir)
		if i := slices.IndexFunc(r.Places, func(p place) bool { return p.ID == id }); i < 0 {
			kind, name, _ := strings.Cut(id, ":")
			r.Places = append(r.Places, place{ID: id, Kind: placeKind(kind), Name: name})
		}
		r.turn(t, id, true)
		if _, err := setRules(t, dir, r); err != nil {
			t.Fatal(err)
		}
		return cvText(t, filepath.Join(dir, rulesFile))
	}
	dir, _ := rulesProject(t, without(brazilsEntry))
	if got := turnOn(t, dir, "remote:Brazil"); !strings.Contains(got, `
      - country: "Brazil"
        only_large_companies: true
        large_company_whitelist: ["nubank", "mercadolivre", "ifood",`) {
		t.Errorf("Brazil did not get the entry of the example:\n%s", got)
	}
	if got := turnOn(t, dir, "remote:Canada"); !strings.Contains(got, "\n      - country: \"Canada\"\n") {
		t.Errorf("Canada did not get a plain entry:\n%s", got)
	}
	if got := turnOn(t, dir, "remote:LATAM"); !strings.Contains(got, "\n      - region: \"LATAM\"\n") {
		t.Errorf("LATAM did not get a plain entry:\n%s", got)
	}
	if got := turnOn(t, dir, "onsite:Porto Alegre"); !strings.Contains(got, "\n      - city: \"Porto Alegre\"\n") {
		t.Errorf("Porto Alegre did not get a plain entry:\n%s", got)
	}
	if err := os.Remove(filepath.Join(dir, "config", "profile_rules.example.yaml")); err != nil {
		t.Fatal(err)
	}
	bare, _ := rulesProject(t, without(brazilsEntry))
	if err := os.Remove(filepath.Join(bare, "config", "profile_rules.example.yaml")); err != nil {
		t.Fatal(err)
	}
	if got := turnOn(t, bare, "remote:Brazil"); !strings.Contains(got, "\n      - country: \"Brazil\"\n") || strings.Contains(got, "only_large_companies: true") {
		t.Errorf("without the example Brazil did not get a plain entry:\n%s", got)
	}
}

func TestRulesSetKeepsTheEntryOfAPlaceTurnedOff(t *testing.T) {
	const mine = "\n      - country: \"Brazil\"   # not PJ\n        block_terms: [\"PJ\"]\n        only_large_companies: true\n        large_company_whitelist: [\"acme\", \"globex\"]\n"
	dir, _ := rulesProject(t, func(rules string) string { return strings.Replace(rules, "\n"+brazilsEntry, mine, 1) })
	for amount := range keptCopies + 2 {
		r := showRules(t, dir)
		r.turn(t, "remote:Brazil", false)
		r.pay("BRL", 9000+amount)
		if _, err := setRules(t, dir, r); err != nil {
			t.Fatal(err)
		}
	}
	for _, on := range []bool{false, true} {
		r := showRules(t, dir)
		r.turn(t, "remote:Brazil", on)
		if _, err := setRules(t, dir, r); err != nil {
			t.Fatal(err)
		}
		got := cvText(t, filepath.Join(dir, rulesFile))
		if !strings.Contains(got, mine) || strings.Contains(got, mine+"        disabled: true\n") == on || strings.Contains(got, "disabled: false") {
			t.Errorf("Brazil turned on %v:\n%s", on, got)
		}
	}
}

func TestRulesNeedAVisaOnlyWhereAPostingMustOfferOne(t *testing.T) {
	for mode, want := range map[string]bool{"uscis_db_or_jd_mention": true, "jd_mention": true, "jd_refusal": false} {
		dir, _ := rulesProject(t, func(rules string) string {
			return strings.Replace(rules, `visa_check_mode: "uscis_db_or_jd_mention"`, `visa_check_mode: "`+mode+`"`, 1)
		})
		r := showRules(t, dir)
		if i := slices.IndexFunc(r.Places, func(p place) bool { return p.ID == "onsite:San Francisco" }); r.Places[i].NeedsVisa != want {
			t.Errorf("%s: San Francisco = %+v, want needs_visa %v", mode, r.Places[i], want)
		}
	}
}

func TestRulesSetLeavesAnEntryDisabledByHandAlone(t *testing.T) {
	const two = "\n      - country: \"Brazil\"\n        block_terms: [\"PJ\"]\n      - country: \"Brazil\"\n        only_large_companies: true\n        large_company_whitelist: [\"acme\"]\n        disabled: true\n"
	dir, _ := rulesProject(t, func(rules string) string { return strings.Replace(rules, "\n"+brazilsEntry, two, 1) })
	r := showRules(t, dir)
	if i := slices.IndexFunc(r.Places, func(p place) bool { return p.ID == "remote:Brazil" }); !r.Places[i].IsOn || r.Places[i].LargeCompaniesOnly {
		t.Errorf("Brazil = %+v, want it on for any company", r.Places[i])
	}
	r.pay("BRL", 9000)
	if _, err := setRules(t, dir, r); err != nil {
		t.Fatal(err)
	}
	if got := cvText(t, filepath.Join(dir, rulesFile)); !strings.Contains(got, two) {
		t.Errorf("the two entries of Brazil changed:\n%s", got)
	}
}

func TestRulesEveryPlaceSurvivesBeingTurnedOffAndOn(t *testing.T) {
	dir, _ := rulesProject(t, asIs)
	load := func() *config.ProfileRules {
		r, err := config.LoadProfileRules(filepath.Join(dir, rulesFile))
		if err != nil {
			t.Fatal(err)
		}
		slices.SortFunc(*regionsOf(r), func(a, b config.RemoteRegion) int { return strings.Compare(a.Label(), b.Label()) })
		slices.SortFunc(*citiesOf(r), func(a, b config.OnsiteCity) int { return strings.Compare(a.Label(), b.Label()) })
		return r
	}
	before, text := load(), cvText(t, filepath.Join(dir, rulesFile))
	for _, p := range showRules(t, dir).Places {
		if !p.IsOn {
			continue
		}
		for _, on := range []bool{false, true} {
			r := showRules(t, dir)
			r.turn(t, p.ID, on)
			if _, err := setRules(t, dir, r); err != nil {
				t.Fatalf("%s, on %v: %v", p.ID, on, err)
			}
			after := showRules(t, dir)
			if got := slices.Contains(after.on(), p.ID); got != on {
				t.Errorf("%s is on = %v, want %v", p.ID, got, on)
			}
			if !reflect.DeepEqual(after.Places, r.Places) {
				t.Errorf("after %s turned on %v the places are %+v, want %+v", p.ID, on, after.Places, r.Places)
			}
		}
		if after := load(); !reflect.DeepEqual(after, before) {
			t.Errorf("after %s went off and on the rules are\n%+v\nwant\n%+v", p.ID, after, before)
		}
		if got := cvText(t, filepath.Join(dir, rulesFile)); got != text {
			t.Errorf("after %s went off and on the file changed:\n%s", p.ID, changedLines(text, got))
		}
	}
}

func TestRulesKnowAPlaceByAnyOfItsNames(t *testing.T) {
	dir, _ := rulesProject(t, func(rules string) string {
		return strings.NewReplacer(`country: "Brazil"
        only`, `country: "Brasil"
        only`, `region: "Worldwide"`, `region: "Anywhere"`, `city: "Curitiba"`, `city: "Récife"`).Replace(rules)
	})
	want := []string{"remote:Brazil", "remote:Worldwide", "remote:Europe", "remote:United States", "remote:Portugal", "onsite:Recife", "onsite:San Francisco"}
	if got := showRules(t, dir).on(); !slices.Equal(got, want) {
		t.Fatalf("places on = %v, want %v", got, want)
	}
	r := showRules(t, dir)
	for _, id := range []string{"remote:Brazil", "remote:Worldwide", "onsite:Recife"} {
		r.turn(t, id, false)
	}
	if _, err := setRules(t, dir, r); err != nil {
		t.Fatal(err)
	}
	if got := showRules(t, dir).on(); len(got) != 4 {
		t.Errorf("places on after three were turned off = %v", got)
	}
	if got := strings.Count(cvText(t, filepath.Join(dir, rulesFile)), "disabled: true"); got != 3 {
		t.Errorf("%d entries are disabled, want 3", got)
	}
}

func TestRulesSetPay(t *testing.T) {
	for name, c := range map[string]struct {
		floors   string
		currency string
		amount   int
		want     string
	}{
		"the same floor for both":     {"{remote: {BRL: 156000}, onsite: {BRL: 156000}}", "BRL", 10000, "{remote: {BRL: 120000}, onsite: {BRL: 120000}}"},
		"a floor of its own on-site":  {"{remote: {USD: 72000}, onsite: {USD: 200000}}", "USD", 7000, "{remote: {USD: 84000}, onsite: {USD: 200000}}"},
		"no floor on-site":            {"{remote: {USD: 72000}, onsite: {}}", "USD", 7000, "{remote: {USD: 84000}, onsite: {}}"},
		"a new currency":              {"{remote: {USD: 72000}, onsite: {}}", "BRL", 10000, "{remote: {USD: 72000, BRL: 120000}, onsite: {BRL: 120000}}"},
		"a floor taken away":          {"{remote: {BRL: 156000}, onsite: {BRL: 156000}}", "BRL", 0, "{remote: {BRL: 0}, onsite: {BRL: 0}}"},
		"no floor stays no floor":     {"{remote: {USD: 72000}}", "BRL", 0, "{remote: {USD: 72000}}"},
		"a floor back after zero":     {"{remote: {GBP: 0}, onsite: {USD: 200000}}", "GBP", 5500, "{remote: {GBP: 66000}, onsite: {USD: 200000}}"},
		"the rounded amount it shows": {"{remote: {EUR: 100000}}", "EUR", 8333, "{remote: {EUR: 100000}}"},
	} {
		dir, _ := rulesProject(t, func(string) string {
			return "freshness: {same_day_only: true}\nstack_rules: {must_have_any: [Swift]}\nsalary_floor: " + c.floors + "\n"
		})
		r := showRules(t, dir)
		r.pay(c.currency, c.amount)
		if _, err := setRules(t, dir, r); err != nil {
			t.Errorf("%s: %v", name, err)
			continue
		}
		if got := cvText(t, filepath.Join(dir, rulesFile)); !strings.HasSuffix(got, "salary_floor: "+c.want+"\n") {
			t.Errorf("%s: %s", name, got)
		}
		e, err := config.LoadProfileRules(filepath.Join(dir, rulesFile))
		if err != nil {
			t.Fatal(err)
		}
		if floor := e.SalaryFloor.Remote[c.currency]; c.amount*12 != int(floor) && c.currency != "EUR" {
			t.Errorf("%s: the annual floor is %v for %d a month", name, floor, c.amount)
		}
	}
}

func TestRulesSetRefusesAndWritesNothing(t *testing.T) {
	dir, rules := rulesProject(t, func(rules string) string {
		return strings.Replace(rules, "required_for: []", `required_for: ["BRL"]`, 1)
	})
	edit := func(change func(*rulesReport)) string {
		r := showRules(t, dir)
		change(r)
		data, err := json.Marshal(r)
		if err != nil {
			t.Fatal(err)
		}
		return string(data)
	}
	for name, c := range map[string]struct{ stdin, want string }{
		"not JSON":            {"terms", "stdin"},
		"an unknown key":      {`{"terms": ["Swift"], "palces": []}`, "palces"},
		"no terms":            {`{"places": []}`, "terms"},
		"an empty list":       {edit(func(r *rulesReport) { r.Terms = []string{} }), "at least one technology"},
		"a blank term":        {edit(func(r *rulesReport) { r.Terms = []string{"Swift", " "} }), "blank"},
		"a kind of its own":   {edit(func(r *rulesReport) { r.Places[0].Kind = "hybrid" }), "hybrid"},
		"a place nobody has":  {edit(func(r *rulesReport) { r.Places = []place{{Kind: placeRemote, Name: "Narnia", IsOn: true}} }), "Narnia"},
		"a place with a name": {edit(func(r *rulesReport) { r.Places[0].Name = " " }), "name"},
		"less than nothing":   {edit(func(r *rulesReport) { r.pay("USD", -1) }), "USD"},
		"half a real":         {`{"terms": ["Swift"], "monthly_salary": [{"currency": "BRL", "amount": 0.5}]}`, "stdin"},
		"not a currency":      {edit(func(r *rulesReport) { r.pay("reais", 10) }), "reais"},
		"a floor it requires": {edit(func(r *rulesReport) { r.pay("BRL", 0) }), "required_for"},
	} {
		out, _, err := runInput(t, dir, c.stdin, "rules", "set", "--json")
		if err == nil || !strings.Contains(err.Error(), c.want) || out != "" {
			t.Errorf("%s: %v, want an error with %q; printed %q", name, err, c.want, out)
		}
		if cvText(t, filepath.Join(dir, rulesFile)) != rules || fileExists(filepath.Join(dir, "data")) {
			t.Fatalf("%s: something was written", name)
		}
	}
	noSettingsDrafts(t, dir)
}

func TestRulesWithoutAResumeOrAFile(t *testing.T) {
	dir, _ := rulesProject(t, asIs)
	if err := os.Remove(filepath.Join(dir, "config", "master_cv.yaml")); err != nil {
		t.Fatal(err)
	}
	if got := fmt.Sprint(showRules(t, dir).Places); strings.Contains(got, "Recife") || !strings.Contains(got, "Curitiba") {
		t.Errorf("places without a resume = %s", got)
	}
	if out, _, err := runInput(t, t.TempDir(), "", "rules", "show", "--json"); err == nil || out != "" {
		t.Errorf("rules show without profile_rules.yaml = %q, %v", out, err)
	}
}
