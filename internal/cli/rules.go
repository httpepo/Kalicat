package cli

import (
	"bytes"
	"cmp"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"maps"
	"math"
	"path/filepath"
	"regexp"
	"slices"
	"strings"

	"github.com/spf13/cobra"

	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/geo"
	"github.com/httpepo/kalico/internal/textutil"
)

const (
	rulesSchema   = 1
	monthsPerYear = 12
)

type rulesReport struct {
	Schema        int          `json:"schema"`
	Terms         []string     `json:"terms"`
	Places        []place      `json:"places"`
	MonthlySalary []monthlyPay `json:"monthly_salary"`
}

type placeKind string

const (
	placeRemote placeKind = "remote"
	placeOnsite placeKind = "onsite"
)

type place struct {
	ID                 string    `json:"id"`
	Kind               placeKind `json:"kind"`
	Name               string    `json:"name"`
	IsOn               bool      `json:"is_on"`
	LargeCompaniesOnly bool      `json:"large_companies_only,omitempty"`
	NeedsVisa          bool      `json:"needs_visa,omitempty"`
}

type monthlyPay struct {
	Currency   string `json:"currency"`
	Amount     int    `json:"amount"`
	Onsite     int    `json:"onsite,omitempty"`
	IsRequired bool   `json:"is_required"`
}

var (
	alwaysOffered = []string{"Brazil", "Worldwide", "Europe", "United States"}
	alwaysPaid    = []string{"BRL", "USD"}
	currencyCode  = regexp.MustCompile(`^[A-Z]{3}$`)
)

func newRulesCmd(g *globals) *cobra.Command {
	var asJSON bool
	show := &cobra.Command{
		Use:   "show",
		Short: "Print what the search looks for: terms, places and minimum pay",
		Long: `Prints three parts of config/profile_rules.yaml: the terms a posting must have one
of (stack_rules.must_have_any), the places and the minimum pay per month. The
places are Brazil, Worldwide, Europe, United States, the city of the resume, and
any other place in the file. Those in the file are on, except those with
disabled: true.

A place can ask for more: a company of large_company_whitelist, or a visa. The
pay is the remote one, with the on-site one next to it when they differ. It
turns a job down only where it is required (salary_floor.required and
required_for), and it is also what the engine asks for when a form wants to know
the expected salary.`,
		Args: cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			return printRules(cmd, g, asJSON)
		},
	}
	set := &cobra.Command{
		Use:   "set",
		Short: "Change what the search looks for, read as JSON from stdin",
		Long: `Reads from stdin the object that rules show --json prints, with the edits made to
it, and writes to config/profile_rules.yaml only what changed.

A place turned off keeps its entry, with disabled: true. A place that is not in
the file gets the entry of profile_rules.example.yaml, else a plain one. The pay
is per month here and per year in the file, in salary_floor.remote, and in
salary_floor.onsite too for a currency whose two floors were the same.

What the engine would refuse is not written. The previous file is kept in
data/config_history, the last 20.`,
		Args: cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			if err := saveRules(g, cmd.InOrStdin()); err != nil {
				return err
			}
			return printRules(cmd, g, asJSON)
		},
	}
	cmd := &cobra.Command{Use: "rules", Short: "Read and change what the search looks for"}
	cmd.PersistentFlags().BoolVar(&asJSON, "json", false, "print the rules as JSON")
	cmd.AddCommand(show, set)
	return cmd
}

func printRules(cmd *cobra.Command, g *globals, asJSON bool) error {
	r, err := config.LoadProfileRules(filepath.Join(g.configDir, config.ProfileRulesFile))
	if err != nil {
		return err
	}
	report := &rulesReport{Schema: rulesSchema, Terms: r.StackRules.MustHaveAny,
		Places: listPlaces(r, resumeCity(g.configDir).City), MonthlySalary: monthlySalary(r.SalaryFloor)}
	if asJSON {
		return printJSON(cmd, report)
	}
	return writeRulesText(cmd.OutOrStdout(), report)
}

func writeRulesText(out io.Writer, r *rulesReport) error {
	fmt.Fprintf(out, "Terms: %s\n\nPlaces\n", strings.Join(r.Terms, ", "))
	w := table(out)
	for _, p := range r.Places {
		state := "off"
		if p.IsOn {
			state = "on"
		}
		fmt.Fprintf(w, "  %s\t%s\t%s\t%s\n", state, p.Kind, p.Name, p.limit())
	}
	w.Flush()
	pay := mapped(r.MonthlySalary, monthlyPay.String)
	_, err := fmt.Fprintf(out, "\nMinimum a month: %s\n", strings.Join(pay, ", "))
	return err
}

func (p place) limit() string {
	switch {
	case p.LargeCompaniesOnly:
		return "only the companies of its list"
	case p.NeedsVisa:
		return "only with visa sponsorship"
	}
	return ""
}

func (p monthlyPay) String() string {
	text := fmt.Sprintf("%s %d", p.Currency, p.Amount)
	var notes []string
	if p.Onsite > 0 {
		notes = append(notes, fmt.Sprintf("%d on-site", p.Onsite))
	}
	if p.Amount > 0 && !p.IsRequired {
		notes = append(notes, "a preference")
	}
	if len(notes) > 0 {
		text += " (" + strings.Join(notes, ", ") + ")"
	}
	return text
}

func newPlace(kind placeKind, name string) place {
	return place{ID: string(kind) + ":" + name, Kind: kind, Name: name}
}

func (p place) key() string {
	if p.Kind == placeRemote {
		return remoteKey(p.Name)
	}
	return onsiteKey(p.Name)
}

func remoteKey(name string) string {
	return "remote:" + cmp.Or(geo.CountryCode(name), geo.RegionTag(name), textutil.Normalize(name))
}

func onsiteKey(name string) string { return "onsite:" + textutil.Normalize(name) }

func keyOfRegion(r config.RemoteRegion) string { return remoteKey(r.Region + r.Country) }

func keyOfCity(c config.OnsiteCity) string { return onsiteKey(c.Label()) }

func regionsOf(r *config.ProfileRules) *[]config.RemoteRegion {
	return &r.WorkplaceRules.Remote.AllowedRegions
}

func citiesOf(r *config.ProfileRules) *[]config.OnsiteCity {
	return &r.WorkplaceRules.OnsiteOrHybrid.Allowed
}

func resumeCity(dir string) config.OnsiteCity {
	cv, _ := config.LoadMasterCV(filepath.Join(dir, config.MasterCVFile))
	if cv == nil {
		return config.OnsiteCity{}
	}
	return config.OnsiteCity{City: cv.Personal.City, Country: cv.Personal.Country}
}

func placesIn(r *config.ProfileRules) []place {
	remote := mapped(*regionsOf(r), func(e config.RemoteRegion) place {
		p := newPlace(placeRemote, e.Region+e.Country)
		p.IsOn, p.LargeCompaniesOnly = !e.Disabled, e.OnlyLargeCompanies
		return p
	})
	onsite := mapped(*citiesOf(r), func(e config.OnsiteCity) place {
		p := newPlace(placeOnsite, e.Label())
		p.IsOn, p.NeedsVisa = !e.Disabled, e.RequireVisaSponsorship
		return p
	})
	return append(remote, onsite...)
}

func placesByKey(r *config.ProfileRules) map[string]place {
	byKey := map[string]place{}
	for _, p := range placesIn(r) {
		if known, repeated := byKey[p.key()]; !repeated || p.IsOn && !known.IsOn {
			byKey[p.key()] = p
		}
	}
	return byKey
}

func listPlaces(r *config.ProfileRules, city string) []place {
	others := placesIn(r)
	slices.SortStableFunc(others, func(a, b place) int { return strings.Compare(a.Name, b.Name) })
	offered := mapped(alwaysOffered, func(name string) place { return newPlace(placeRemote, name) })
	if city != "" {
		offered = append(offered, newPlace(placeOnsite, city))
	}
	inFile, listed := placesByKey(r), map[string]bool{}
	var places []place
	for _, kind := range []placeKind{placeRemote, placeOnsite} {
		for _, p := range slices.Concat(offered, others) {
			key := p.key()
			if p.Kind != kind || listed[key] {
				continue
			}
			listed[key] = true
			if known, ok := inFile[key]; ok {
				known.ID, known.Name = p.ID, p.Name
				p = known
			}
			places = append(places, p)
		}
	}
	return places
}

func monthlySalary(f config.SalaryFloor) []monthlyPay {
	currencies := slices.Clone(alwaysPaid)
	for _, c := range slices.Sorted(maps.Keys(f.Remote)) {
		if !slices.Contains(currencies, c) {
			currencies = append(currencies, c)
		}
	}
	return mapped(currencies, func(c string) monthlyPay {
		pay := monthlyPay{Currency: c, Amount: perMonth(f.Remote[c]), IsRequired: f.IsRequiredFor(c)}
		if onsite := perMonth(f.Onsite[c]); onsite != pay.Amount {
			pay.Onsite = onsite
		}
		return pay
	})
}

func perMonth(annual float64) int { return int(math.Round(annual / monthsPerYear)) }

func readRulesEdit(in io.Reader) (*rulesReport, error) {
	var r rulesReport
	dec := json.NewDecoder(in)
	dec.DisallowUnknownFields()
	if err := dec.Decode(&r); err != nil {
		return nil, fmt.Errorf("the edited rules on stdin: %w", err)
	}
	if r.Terms == nil {
		return nil, errors.New(`the edited rules on stdin have no "terms"`)
	}
	for i, term := range r.Terms {
		if r.Terms[i] = strings.TrimSpace(term); r.Terms[i] == "" {
			return nil, fmt.Errorf("terms[%d] is blank", i)
		}
	}
	for i, p := range r.Places {
		if p.Kind != placeRemote && p.Kind != placeOnsite {
			return nil, fmt.Errorf("places[%d] has the kind %q, not remote or onsite", i, p.Kind)
		}
		if textutil.Normalize(p.Name) == "" {
			return nil, fmt.Errorf("places[%d] has no name", i)
		}
	}
	for _, p := range r.MonthlySalary {
		if !currencyCode.MatchString(p.Currency) {
			return nil, fmt.Errorf("%q is not a currency code like BRL", p.Currency)
		}
		if p.Amount < 0 {
			return nil, fmt.Errorf("the minimum pay in %s is below zero", p.Currency)
		}
	}
	return &r, nil
}

func saveRules(g *globals, in io.Reader) error {
	want, err := readRulesEdit(in)
	if err != nil {
		return err
	}
	file, err := openConfigFile(g.configDir, config.ProfileRulesFile)
	if err != nil {
		return err
	}
	defer file.close()
	history, err := rulesHistory(g.configDir)
	if err != nil {
		return err
	}
	example, err := config.LoadProfileRules(filepath.Join(g.configDir, "profile_rules.example.yaml"))
	if err != nil {
		example = &config.ProfileRules{}
	}
	edited, err := config.EditProfileRules(file.data, func(r *config.ProfileRules) error {
		r.StackRules.MustHaveAny = want.Terms
		setFloors(&r.SalaryFloor, want.MonthlySalary)
		return switchPlaces(r, want.Places, example, resumeCity(g.configDir))
	})
	if err != nil || bytes.Equal(edited, file.data) {
		return err
	}
	return file.replace(edited, history)
}

func switchPlaces(r *config.ProfileRules, places []place, example *config.ProfileRules, resumeCity config.OnsiteCity) error {
	inFile, remote, onsite := placesByKey(r), regionsOf(r), citiesOf(r)
	for _, p := range places {
		key := p.key()
		known, ok := inFile[key]
		if p.IsOn == known.IsOn {
			continue
		}
		inFile[key] = p
		switch {
		case ok:
			for i, e := range *remote {
				if keyOfRegion(e) == key {
					(*remote)[i].Disabled = !p.IsOn
				}
			}
			for i, e := range *onsite {
				if keyOfCity(e) == key {
					(*onsite)[i].Disabled = !p.IsOn
				}
			}
		case p.Kind == placeRemote:
			plain, err := plainRegion(p.Name)
			if err != nil {
				return err
			}
			*remote = append(*remote, entriesFor(key, *regionsOf(example), keyOfRegion, plain)...)
		default:
			plain := config.OnsiteCity{City: p.Name}
			if keyOfCity(resumeCity) == key {
				plain = resumeCity
			}
			*onsite = append(*onsite, entriesFor(key, *citiesOf(example), keyOfCity, plain)...)
		}
	}
	return nil
}

func plainRegion(name string) (config.RemoteRegion, error) {
	switch {
	case geo.IsKnownRegion(name):
		return config.RemoteRegion{Region: name}, nil
	case geo.CountryCode(name) != "":
		return config.RemoteRegion{Country: name}, nil
	}
	return config.RemoteRegion{}, fmt.Errorf("%q is not a country or a region the engine knows", name)
}

func entriesFor[E any](key string, known []E, keyOf func(E) string, plain E) []E {
	entries := slices.DeleteFunc(slices.Clone(known), func(e E) bool { return keyOf(e) != key })
	if len(entries) == 0 {
		return []E{plain}
	}
	return entries
}

func rulesHistory(dir string) (string, error) {
	eng, err := config.LoadEngine(filepath.Join(dir, config.EngineFile))
	if err != nil {
		return "", err
	}
	return filepath.Join(eng.Paths.DataDir, "config_history"), nil
}

func setFloors(f *config.SalaryFloor, pay []monthlyPay) {
	for _, p := range pay {
		before := f.Remote[p.Currency]
		if p.Amount == perMonth(before) {
			continue
		}
		floors := []*map[string]float64{&f.Remote}
		_, isRemote := f.Remote[p.Currency]
		if onsite, isOnsite := f.Onsite[p.Currency]; isOnsite == isRemote && onsite == before {
			floors = append(floors, &f.Onsite)
		}
		for _, floor := range floors {
			if *floor == nil {
				*floor = map[string]float64{}
			}
			(*floor)[p.Currency] = float64(p.Amount) * monthsPerYear
		}
	}
}
