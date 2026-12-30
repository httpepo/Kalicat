package db

import (
	"context"
	"fmt"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/httpepo/kalico/internal/job"
)

func activityLines(t *testing.T, s *Store, limit int) []string {
	t.Helper()
	activity, err := s.RecentActivity(context.Background(), limit)
	if err != nil {
		t.Fatal(err)
	}
	var lines []string
	for _, a := range activity {
		line := a.At.UTC().Format("15:04") + " " + string(a.Kind)
		if a.Kind == ActivityNewJobs {
			line += fmt.Sprintf(" %d %s", a.Count, strings.Join(a.Sources, "+"))
		} else {
			line += fmt.Sprintf(" #%d %s/%s %s", a.JobID, a.Company, a.Title, a.Detail)
		}
		lines = append(lines, strings.TrimSpace(line))
	}
	return lines
}

func sameLines(t *testing.T, got, want []string) {
	t.Helper()
	if !slices.Equal(got, want) {
		t.Errorf("activity:\n%s\nwant:\n%s", strings.Join(got, "\n"), strings.Join(want, "\n"))
	}
}

func TestRecentActivityTellsWhatHappenedToTheJobs(t *testing.T) {
	ctx := context.Background()
	s, now := newStore(t)
	at := func(clock string) {
		parsed, err := time.Parse("15:04", clock)
		if err != nil {
			t.Fatal(err)
		}
		*now = time.Date(2026, 11, 26, parsed.Hour(), parsed.Minute(), 0, 0, time.UTC)
	}
	add := func(company string) *job.Job {
		j := &job.Job{Posting: job.Posting{Source: "lever", ExternalID: company, Company: company, Title: "iOS Engineer"}, Status: job.StatusQueued}
		if err := s.InsertJob(ctx, j); err != nil {
			t.Fatal(err)
		}
		return j
	}
	apply := func(j *job.Job, start, end string, st job.Status, detail string) int64 {
		at(start)
		id, err := s.StartApplication(ctx, j.ID, "lever", j.CompanyKey)
		if err != nil {
			t.Fatal(err)
		}
		at(end)
		if err := s.FinishApplication(ctx, id, j.ID, st, detail); err != nil {
			t.Fatal(err)
		}
		return id
	}
	at("07:00")
	acme, beta, gamma, delta, epsilon, zeta := add("Acme"), add("Beta"), add("Gamma"), add("Delta"), add("Epsilon"), add("Zeta")
	confirmed := apply(acme, "08:00", "08:01", job.StatusSubmitted, "confirmed on page: thank you")
	apply(beta, "08:30", "08:31", job.StatusFailed, "browser: chrome crashed")
	apply(gamma, "09:00", "09:01", job.StatusSkippedCaptcha, "after submit: captcha")
	at("09:30")
	if err := s.SetStatus(ctx, delta.ID, job.StatusReviewGeo, "hybrid in Lisbon"); err != nil {
		t.Fatal(err)
	}
	at("09:40")
	if err := s.SetStatus(ctx, epsilon.ID, job.StatusGapPartial, "asks for GraphQL"); err != nil {
		t.Fatal(err)
	}
	at("10:00")
	if err := s.ConfirmApplication(ctx, confirmed, acme.ID); err != nil {
		t.Fatal(err)
	}
	for clock, kind := range map[string]job.ReplyKind{"10:05": job.ReplyOther, "10:10": job.ReplyInterview, "10:20": job.ReplyRejection} {
		at(clock)
		saveReply(t, s, Reply{MessageID: clock, ApplicationID: confirmed, Kind: kind, ReceivedAt: *now})
	}
	at("10:30")
	if _, err := s.StartApplication(ctx, zeta.ID, "lever", zeta.CompanyKey); err != nil {
		t.Fatal(err)
	}
	want := []string{
		"10:20 reply #1 Acme/iOS Engineer rejection",
		"10:10 reply #1 Acme/iOS Engineer interview",
		"10:00 confirmed #1 Acme/iOS Engineer",
		"09:40 review #5 Epsilon/iOS Engineer asks for GraphQL",
		"09:30 review #4 Delta/iOS Engineer hybrid in Lisbon",
		"08:31 failed #2 Beta/iOS Engineer browser: chrome crashed",
		"08:01 submitted #1 Acme/iOS Engineer",
	}
	sameLines(t, activityLines(t, s, 50), want)
	sameLines(t, activityLines(t, s, 3), want[:3])
}

func TestRecentActivityGroupsTheSourcesOfOneCollection(t *testing.T) {
	ctx := context.Background()
	s, now := newStore(t)
	morning := *now
	run := func(minute int, source string, inserted int) {
		*now = morning.Add(time.Duration(minute) * time.Minute)
		id, err := s.StartSourceRun(ctx, source)
		if err != nil {
			t.Fatal(err)
		}
		if err := s.FinishSourceRun(ctx, id, 100, inserted, nil); err != nil {
			t.Fatal(err)
		}
	}
	run(0, "lever", 2)
	run(1, "ashby", 3)
	run(2, "greenhouse", 0)
	run(10, "lever", 1)
	run(11, "ashby", 4)
	run(21, "ashby", 1)
	run(22, "greenhouse", 5)
	run(60, "himalayas", 0)
	run(90, "remoteok", 7)
	want := []string{
		"13:30 new_jobs 7 remoteok",
		"12:22 new_jobs 5 greenhouse",
		"12:21 new_jobs 5 ashby",
		"12:10 new_jobs 6 ashby+lever",
	}
	sameLines(t, activityLines(t, s, 50), want)
	for limit := range want {
		sameLines(t, activityLines(t, s, limit), want[:limit])
	}
}

func TestDecisionsSinceReadsOnlyTheRecentOnes(t *testing.T) {
	ctx := context.Background()
	s, now := newStore(t)
	today := *now
	for _, c := range []struct {
		id   string
		days int
		st   job.Status
	}{{"old", 31, job.StatusRejected}, {"edge", 30, job.StatusRejected}, {"new", 1, job.StatusGapPartial}, {"other", 1, job.StatusQueued}} {
		*now = today.AddDate(0, 0, -c.days)
		j := &job.Job{Posting: job.Posting{Source: "lever", ExternalID: c.id, Title: "iOS Engineer"}, Status: c.st, Reason: c.id,
			AuditCategory: "category of " + c.id, AuditJSON: "audit of " + c.id}
		if err := s.InsertJob(ctx, j); err != nil {
			t.Fatal(err)
		}
	}
	got, err := s.DecisionsSince(ctx, today.AddDate(0, 0, -30), job.StatusRejected, job.StatusGapPartial)
	slices.SortFunc(got, func(a, b Decision) int { return strings.Compare(a.Reason, b.Reason) })
	want := []Decision{{job.StatusRejected, "edge", "category of edge", "audit of edge"},
		{job.StatusGapPartial, "new", "category of new", "audit of new"}}
	if err != nil || !slices.Equal(got, want) {
		t.Errorf("decisions = %+v, %v; want %+v", got, err, want)
	}
}
