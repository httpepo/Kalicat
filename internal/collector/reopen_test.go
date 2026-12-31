package collector

import (
	"context"
	"io"
	"log/slog"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/db"
	"github.com/httpepo/kalico/internal/job"
	"github.com/httpepo/kalico/internal/rules"
)

func reopenCollector(t *testing.T) (*Collector, *config.ProfileRules, *db.Store, time.Time) {
	t.Helper()
	store, now := tempStore(t)
	r, err := config.LoadProfileRules(filepath.Join("..", "..", "config", "profile_rules.example.yaml"))
	if err != nil {
		t.Fatal(err)
	}
	col := &Collector{Store: store, Rules: &rules.Engine{Rules: r, Visa: store, Now: store.Now},
		Log: slog.New(slog.NewTextHandler(io.Discard, nil))}
	return col, r, store, *now
}

// Seen on 27/11: a posting skipped under an older
// profile_rules.yaml is looked at again with the current rules when it is
// seen again, whatever rule had skipped it.
func TestStoreReopensWhenTheRulesChange(t *testing.T) {
	ctx := context.Background()
	col, r, store, now := reopenCollector(t)
	p := job.Posting{Source: "ashby", ExternalID: "truelogic-1", ATS: job.ATSAshby, CompanySlug: "truelogic", Company: "Truelogic",
		Title: "Senior iOS Engineer", Location: "Bogota", Countries: []string{"CO"}, Workplace: job.Remote,
		Description: "Native iOS app in Swift and SwiftUI for a travel platform.",
		ApplyURL:    "https://jobs.ashbyhq.com/truelogic/1/application", PublishedAt: now.Add(-3 * time.Hour)}
	j, isNew, err := col.store(ctx, &p)
	if err != nil || !isNew || j.Status != job.StatusSkippedRules || strings.HasPrefix(j.Reason, "freshness:") {
		t.Fatalf("without LATAM: %+v %v %v", j, isNew, err)
	}
	reason := j.Reason
	if j, isNew, err = col.store(ctx, &p); err != nil || isNew || j.Status != job.StatusSkippedRules || j.Reason != reason {
		t.Fatalf("unchanged rules: %s %q %v %v; the decision must stay", j.Status, j.Reason, isNew, err)
	}
	r.WorkplaceRules.Remote.AllowedRegions = append(r.WorkplaceRules.Remote.AllowedRegions,
		config.RemoteRegion{Region: "LATAM", AllowedLanguages: []string{"en"}})
	j, isNew, err = col.store(ctx, &p)
	if err != nil || !isNew || j.Status != job.StatusNew {
		t.Fatalf("with LATAM: %+v %v %v", j, isNew, err)
	}
	if got, _ := store.GetJob(ctx, j.ID); got.Status != job.StatusNew || got.Region != "remote:LATAM" {
		t.Errorf("stored = %s %q", got.Status, got.Region)
	}
}

func TestStoreKeepsTheTextTheRulesAccepted(t *testing.T) {
	ctx := context.Background()
	col, _, store, now := reopenCollector(t)
	p := job.Posting{Source: "ashby", ExternalID: "acme-1", ATS: job.ATSAshby, CompanySlug: "acme", Company: "Acme",
		Title: "Senior iOS Engineer", Location: "Remote - Canada", Countries: []string{"CA"}, Workplace: job.Remote,
		Description: "Native iOS app in Swift and SwiftUI for a travel platform.",
		ApplyURL:    "https://jobs.ashbyhq.com/acme/1/application", PublishedAt: now.Add(-time.Hour)}
	if j, _, err := col.store(ctx, &p); err != nil || j.Status != job.StatusSkippedRules {
		t.Fatalf("in Canada: %+v %v", j, err)
	}
	if _, err := store.SQL().Exec(`UPDATE jobs SET audit_category = 'ALTA_ADERENCIA', audit_json = '{}'`); err != nil {
		t.Fatal(err)
	}
	p.Title, p.Location, p.Locations, p.Countries = "Staff iOS Engineer", "Remote - Worldwide", []string{"Anywhere"}, nil
	p.Description, p.Salary, p.Tags = "Native iOS app in Swift for a travel platform, from anywhere.", "$200k", []string{"swift"}
	j, _, err := col.store(ctx, &p)
	if err != nil || j.Status != job.StatusNew {
		t.Fatalf("edited to worldwide: %+v %v", j, err)
	}
	got, err := store.GetJob(ctx, j.ID)
	if err != nil {
		t.Fatal(err)
	}
	if got.Title != p.Title || got.Location != p.Location || !slices.Equal(got.Locations, p.Locations) || len(got.Countries) != 0 ||
		got.Description != p.Description || got.Salary != p.Salary || !slices.Equal(got.Tags, p.Tags) || got.ApplyURL != p.ApplyURL {
		t.Errorf("stored = %+v, want the text the rules accepted", got.Posting)
	}
	if got.AuditCategory != "" || got.AuditJSON != "" {
		t.Errorf("the audit of the old text stayed: %q %q", got.AuditCategory, got.AuditJSON)
	}
	if d := col.Rules.EvaluateIgnoringAge(ctx, &got.Posting); !d.Accept {
		t.Errorf("the rules refuse the stored text: %s", d.Reason)
	}
}

// The matcher and the pre-flight skip a job as "stale:" from its stored date
// and application.max_age_hours: a job board re-dating the posting must not
// reopen it, or it would go back and forth every cycle.
func TestStoreLeavesStaleSkipsAlone(t *testing.T) {
	ctx := context.Background()
	col, _, store, now := reopenCollector(t)
	p := job.Posting{Source: "remoteok", ExternalID: "nilo-1", Company: "Nilo", Title: "Senior iOS Engineer",
		Location: "Remote - Europe", Workplace: job.Remote, Description: "We build our iOS app in Swift and SwiftUI.",
		PublishedAt: now.Add(-60 * time.Hour)}
	stale := &job.Job{Posting: p, Status: job.StatusSkippedRules, Reason: "stale: older than 48h before matching"}
	if err := store.InsertJob(ctx, stale); err != nil {
		t.Fatal(err)
	}
	p.PublishedAt = now.Add(-time.Hour)
	j, isNew, err := col.store(ctx, &p)
	if err != nil || isNew || j.Status != job.StatusSkippedRules || j.Reason != stale.Reason {
		t.Errorf("re-dated posting: %s %q %v %v; want the stale skip kept", j.Status, j.Reason, isNew, err)
	}
}
