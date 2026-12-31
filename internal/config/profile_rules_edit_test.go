package config

import (
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
)

func exampleRules(t *testing.T) string {
	t.Helper()
	data, err := os.ReadFile(filepath.Join(exampleDir, "profile_rules.example.yaml"))
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

func editRules(source string, changes ...func(*ProfileRules)) (string, error) {
	for _, change := range changes {
		edited, err := EditProfileRules([]byte(source), func(r *ProfileRules) error {
			change(r)
			return nil
		})
		if err != nil {
			return "", err
		}
		source = string(edited)
	}
	return source, nil
}

func remoteIn(names ...string) func(RemoteRegion) bool {
	return func(r RemoteRegion) bool { return slices.Contains(names, r.Region+r.Country) }
}

func TestEditProfileRulesChangesOnlyTheLinesOfTheEdit(t *testing.T) {
	source := exampleRules(t)
	remote := func(r *ProfileRules) *[]RemoteRegion { return &r.WorkplaceRules.Remote.AllowedRegions }
	onsite := func(r *ProfileRules) *[]OnsiteCity { return &r.WorkplaceRules.OnsiteOrHybrid.Allowed }
	for _, c := range []struct {
		name    string
		changes []func(*ProfileRules)
		want    string
	}{
		{"nothing", []func(*ProfileRules){func(*ProfileRules) {}}, ``},
		{"a term removed and one added", []func(*ProfileRules){func(r *ProfileRules) {
			r.StackRules.MustHaveAny = []string{"Swift", "iOS", "SwiftUI", "UIKit", "macOS", "visionOS"}
		}}, `
-  must_have_any: ["Swift", "iOS", "SwiftUI", "UIKit", "macOS", "watchOS"]
+  must_have_any: ["Swift", "iOS", "SwiftUI", "UIKit", "macOS", "visionOS"]`},
		{"a floor keeps its comment", []func(*ProfileRules){func(r *ProfileRules) { r.SalaryFloor.Remote["BRL"] = 120000 }}, `
-    BRL: 156000    # R$ 13k/month
+    BRL: 120000    # R$ 13k/month`},
		{"a floor removed", []func(*ProfileRules){func(r *ProfileRules) { r.SalaryFloor.Remote["USD"] = 0 }}, `
-    USD: 72000     # US$ 6k/month
+    USD: 0     # US$ 6k/month`},
		{"a place turned off keeps its entry and its comments", []func(*ProfileRules){func(r *ProfileRules) {
			(*remote(r))[2].Disabled = true
		}}, `
+        disabled: true`},
		{"new currencies, one with a long number", []func(*ProfileRules){func(r *ProfileRules) {
			r.SalaryFloor.Remote["GBP"], r.SalaryFloor.Onsite["JPY"] = 60000.5, 12000000
		}}, `
+    GBP: 60000.5
+    JPY: 12000000`},
		{"a remote place removed", []func(*ProfileRules){func(r *ProfileRules) {
			*remote(r) = slices.DeleteFunc(*remote(r), remoteIn("Portugal"))
		}}, `
-      - country: "Portugal"
-        allowed_languages: ["pt", "en"]`},
		{"a remote place removed with its comment", []func(*ProfileRules){func(r *ProfileRules) {
			*remote(r) = slices.DeleteFunc(*remote(r), remoteIn("Worldwide"))
		}}, `
-      # Global remote ("Anywhere", "Worldwide"): open to candidates in Brazil.
-      # Remove this entry to accept only the markets above.
-      - region: "Worldwide"
-        allowed_languages: ["en"]
-        block_terms: ["US Citizen Only", "Security Clearance"]`},
		{"a place removed, then another added", []func(*ProfileRules){
			func(r *ProfileRules) { *remote(r) = slices.DeleteFunc(*remote(r), remoteIn("Europe")) },
			func(r *ProfileRules) {
				*remote(r) = append(*remote(r), RemoteRegion{Country: "Canada", AllowedLanguages: []string{"en"}, OnlyLargeCompanies: true,
					LargeCompanyWhitelist: []string{"acme", "globex"}})
			},
		}, `
-      - region: "Europe"
-        allowed_languages: ["en"]                  # Europe: English-language postings only
+      - country: "Canada"
+        allowed_languages: ["en"]
+        only_large_companies: true
+        large_company_whitelist: ["acme", "globex"]`},
		{"every city removed", []func(*ProfileRules){func(r *ProfileRules) { *onsite(r) = []OnsiteCity{} }}, `
-    allowed:
-      - city: "Curitiba"
-        country: "Brazil"
-        require_visa_sponsorship: false
-      - city: "San Francisco"
-        aliases: ["San Francisco Bay Area", "SF", "Palo Alto", "Mountain View", "Cupertino"]
-        country: "United States"
-        require_visa_sponsorship: true
-        visa_check_mode: "uscis_db_or_jd_mention"   # USCIS H-1B history OR explicit mention in the JD; "jd_refusal" only rejects a JD that refuses
-        # Rejected when the description names one of these and offers no visa
-        # sponsorship (USCIS history alone does not count as an offer).
-        block_terms: ["US Citizen Only", "Security Clearance"]
+    allowed: []`},
	} {
		t.Run(c.name, func(t *testing.T) {
			got, err := editRules(source, c.changes...)
			if err != nil {
				t.Fatal(err)
			}
			if _, _, both := changedLines(source, got); both != c.want {
				t.Errorf("changed lines:%s\nwant:%s", both, c.want)
			}
		})
	}
}

func TestEditProfileRulesKeepsTheCommentsInsideBrackets(t *testing.T) {
	const source = `freshness: {same_day_only: true}
stack_rules: {must_have_any: [Swift]}
workplace_rules:
  remote:
    allowed_regions: [ # where
      {country: Brazil, # home
       block_terms: [PJ]}, # not PJ
      {region: Worldwide # anywhere
      }, # the end
    ]
`
	turn := func(off bool) func(*ProfileRules) {
		return func(r *ProfileRules) {
			for i := range r.WorkplaceRules.Remote.AllowedRegions {
				r.WorkplaceRules.Remote.AllowedRegions[i].Disabled = off
			}
		}
	}
	off, err := editRules(source, turn(true))
	want := strings.NewReplacer("[PJ]}", "[PJ], disabled: true}", "Worldwide #", "Worldwide, disabled: true #").Replace(source)
	if err != nil || off != want {
		t.Errorf("both off: %v\n%s\nwant\n%s", err, off, want)
	}
	if on, err := editRules(off, turn(false)); err != nil || on != source {
		t.Errorf("both on again: %v\n%s\nwant\n%s", err, on, source)
	}
	more, err := editRules(source, turn(true), func(r *ProfileRules) {
		regions := &r.WorkplaceRules.Remote.AllowedRegions
		*regions = append(*regions, RemoteRegion{Country: "Portugal"})
	})
	if err != nil || !strings.Contains(more, "# home") || !strings.Contains(more, "# anywhere") || !strings.Contains(more, `{country: "Portugal"}`) {
		t.Errorf("both off and one more place: %v\n%s", err, more)
	}
	bare := strings.Replace(strings.SplitAfter(source, "allowed_regions: ")[0], "allowed_regions: ", "allowed_regions: [country: Brazil]\n", 1)
	if got, err := editRules(bare, turn(true)); err != nil || !strings.Contains(got, `[{country: "Brazil", disabled: true}]`) {
		t.Errorf("an entry without braces: %v\n%s", err, got)
	}
}

func TestEditProfileRulesTakesTheMarkOutOfAPlaceTurnedOn(t *testing.T) {
	const head = "freshness: {same_day_only: true}\nstack_rules: {must_have_any: [Swift]}\nworkplace_rules:\n  remote:\n    allowed_regions:\n"
	for name, c := range map[string]struct{ off, on string }{
		"its own line":            {"      - country: Brazil\n        disabled: true\n        block_terms: [PJ]\n", "      - country: Brazil\n        block_terms: [PJ]\n"},
		"the last line":           {"      - country: Brazil\n        disabled: true", "      - country: Brazil"},
		"with a comment":          {"      - country: Brazil\n        disabled: true   # until June\n", "      - country: Brazil\n        disabled: false   # until June\n"},
		"next to the dash":        {"      - disabled: true\n        country: Brazil\n", "      - disabled: false\n        country: Brazil\n"},
		"in braces":               {"      - {country: Brazil, disabled: true}\n", "      - {country: Brazil}\n"},
		"in the middle of braces": {"      - {country: Brazil, disabled: true, block_terms: [PJ]}\n", "      - {country: Brazil, block_terms: [PJ]}\n"},
		"first in braces":         {"      - {disabled: true, country: Brazil}\n", "      - {disabled: false, country: Brazil}\n"},
		"braces over lines":       {"      - {\n        country: Brazil,\n        disabled: true\n        }\n", "      - {\n        country: Brazil,\n        }\n"},
	} {
		got, err := editRules(head+c.off, func(r *ProfileRules) { r.WorkplaceRules.Remote.AllowedRegions[0].Disabled = false })
		if err != nil || got != head+c.on {
			t.Errorf("%s: %v\n%s\nwant\n%s", name, err, strings.TrimPrefix(got, head), c.on)
		}
	}
}

func TestEditProfileRulesAddsMissingSections(t *testing.T) {
	const small = `freshness: {same_day_only: true}   # today only
stack_rules:
  must_have_any:
    - Swift   # the language
`
	got, err := editRules(small, func(r *ProfileRules) {
		r.StackRules.MustHaveAny = append(r.StackRules.MustHaveAny, "iOS")
		r.WorkplaceRules.Remote.AllowedRegions = []RemoteRegion{{Country: "Brazil"}}
		r.WorkplaceRules.OnsiteOrHybrid.Allowed = []OnsiteCity{{City: "Recife", Country: "Brazil"}}
		r.SalaryFloor.Remote = map[string]float64{"USD": 60000, "BRL": 156000}
	})
	const want = `freshness: {same_day_only: true}   # today only

workplace_rules:
  onsite_or_hybrid:
    allowed:
      - city: "Recife"
        country: "Brazil"
  remote:
    allowed_regions:
      - country: "Brazil"
stack_rules:
  must_have_any:
    - Swift   # the language
    - "iOS"

salary_floor:
  remote:
    BRL: 156000
    USD: 60000
`
	if err != nil || got != want {
		t.Errorf("%v\n%s\nwant:\n%s", err, got, want)
	}
	braces := "freshness: {same_day_only: true}\nstack_rules: {must_have_any: [Swift]}\nsalary_floor: {remote: {USD: 1}, onsite: {}}\n"
	got, err = editRules(braces, func(r *ProfileRules) {
		r.SalaryFloor.Remote["USD"], r.SalaryFloor.Remote["BRL"] = 60000, 156000
		r.SalaryFloor.Onsite = map[string]float64{"BRL": 156000}
	})
	if want := strings.Replace(braces, "{remote: {USD: 1}, onsite: {}}", "{remote: {USD: 60000, BRL: 156000}, onsite: {BRL: 156000}}", 1); err != nil || got != want {
		t.Errorf("in braces: %v\n%s\nwant:\n%s", err, got, want)
	}
}

func TestEditProfileRulesRefusesWhatWouldNotLoad(t *testing.T) {
	source := exampleRules(t)
	for name, c := range map[string]struct {
		change func(*ProfileRules)
		want   string
	}{
		"no term": {func(r *ProfileRules) { r.StackRules.MustHaveAny = []string{} }, "must_have_any must list at least one technology"},
		"a region that is a country too": {func(r *ProfileRules) { r.WorkplaceRules.Remote.AllowedRegions[0].Country = "Spain" },
			"must set exactly one of region or country"},
	} {
		if got, err := editRules(source, c.change); err == nil || !strings.Contains(err.Error(), c.want) || got != "" {
			t.Errorf("%s: %v, want an error with %q", name, err, c.want)
		}
	}
	if _, err := editRules("stack_rules: [\n", func(*ProfileRules) {}); err == nil {
		t.Error("edited a file that is not YAML")
	}
	shared := "freshness: {same_day_only: true}\nstack_rules: {must_have_any: &terms [Swift], title_keep_any: *terms}\n"
	if got, err := editRules(shared, func(r *ProfileRules) { r.StackRules.MustHaveAny = []string{"iOS"} }); err == nil {
		t.Errorf("an edit that also changes another value was saved:\n%s", got)
	}
}
