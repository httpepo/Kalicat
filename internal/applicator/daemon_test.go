package applicator

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/httpepo/kalico/internal/db"
	"github.com/httpepo/kalico/internal/job"
)

func startDaemon(t *testing.T, r *Runner) (stop func()) {
	t.Helper()
	ctx, cancel := context.WithCancel(context.Background())
	done := make(chan error, 1)
	go func() { done <- r.Daemon(ctx) }()
	stopped := false
	stop = func() {
		if stopped {
			return
		}
		stopped = true
		cancel()
		if err := <-done; err != nil {
			t.Errorf("Daemon = %v", err)
		}
	}
	t.Cleanup(stop)
	return stop
}

func eventually(t *testing.T, what string, happened func() bool) {
	t.Helper()
	for deadline := time.Now().Add(10 * time.Second); !happened(); time.Sleep(10 * time.Millisecond) {
		if time.Now().After(deadline) {
			t.Fatalf("still waiting for %s", what)
		}
	}
}

func savedNextApplication(t *testing.T, store *db.Store) time.Time {
	t.Helper()
	at, _, err := store.NextApplication(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	return at
}

func TestDaemonWaitsWhilePaused(t *testing.T) {
	old := pausePoll
	pausePoll = 10 * time.Millisecond
	defer func() { pausePoll = old }()
	ctx := context.Background()
	r := emailRunner(t, t.TempDir(), &fakeMailbox{})
	var logs bytes.Buffer
	r.Log = slog.New(slog.NewTextHandler(&logs, nil))
	j := queuedJob(t, r, job.Posting{ExternalID: "no-channel", Company: "Acme", URL: "https://jobs.example.com/acme"}, "")
	if err := r.Store.PauseApplying(ctx); err != nil {
		t.Fatal(err)
	}
	stop := startDaemon(t, r)
	time.Sleep(20 * pausePoll)
	if got := stored(t, r.Store, j.ID); got.Status != job.StatusQueued {
		t.Fatalf("the paused daemon took the job: %s", got.Status)
	}
	if err := r.Store.ResumeApplying(ctx); err != nil {
		t.Fatal(err)
	}
	eventually(t, "the resumed daemon to take the job", func() bool {
		return stored(t, r.Store, j.ID).Status == job.StatusSkippedDomain
	})
	stop()
	for _, line := range []string{"applying paused", "applying resumed"} {
		if n := strings.Count(logs.String(), line); n != 1 {
			t.Errorf("%q logged %d times, want 1:\n%s", line, n, logs.String())
		}
	}
}

func TestDaemonSavesWhenItAppliesNext(t *testing.T) {
	resumes := t.TempDir()
	resume := filepath.Join(resumes, "Acme.pdf")
	writeFile(t, resume)
	r := emailRunner(t, resumes, &fakeMailbox{})
	j := queuedJob(t, r, job.Posting{ExternalID: "mail", Company: "Acme", ApplyEmail: "jobs@acme.test"}, resume)
	before := time.Now().Truncate(time.Second)
	startDaemon(t, r)
	eventually(t, "the time of the next application", func() bool {
		return savedNextApplication(t, r.Store).After(before.Add(time.Minute))
	})
	at := savedNextApplication(t, r.Store)
	if at.Before(before.Add(20*time.Minute)) || at.After(time.Now().Add(40*time.Minute)) {
		t.Errorf("next application at %v, want 20 to 40 minutes after %v", at, before)
	}
	if got := stored(t, r.Store, j.ID); got.Status != job.StatusSubmitted {
		t.Errorf("job %s, want SUBMITTED", got.Status)
	}
}

func TestDaemonSavesWhenTheDailyCapEnds(t *testing.T) {
	ctx := context.Background()
	r := emailRunner(t, t.TempDir(), &fakeMailbox{})
	r.App.MaxPerDay = 1
	r.Location = time.FixedZone("UTC-3", -3*60*60)
	now := time.Date(2026, 12, 13, 18, 0, 0, 0, time.UTC)
	r.Store.Now = func() time.Time { return now }
	sent := queuedJob(t, r, job.Posting{ExternalID: "sent", Company: "Acme"}, "")
	id, err := r.Store.StartApplication(ctx, sent.ID, job.ChannelEmail, "acme")
	if err != nil {
		t.Fatal(err)
	}
	if err := r.Store.FinishApplication(ctx, id, sent.ID, job.StatusSubmitted, "e-mailed jobs@acme.test"); err != nil {
		t.Fatal(err)
	}
	startDaemon(t, r)
	eventually(t, "the end of the daily cap", func() bool { return savedNextApplication(t, r.Store).After(now) })
	midnight := time.Date(2026, 12, 14, 0, 0, 0, 0, r.Location)
	if at := savedNextApplication(t, r.Store); at.Before(midnight.Add(time.Minute)) || at.After(midnight.Add(15*time.Minute)) {
		t.Errorf("next application at %v, want 1 to 15 minutes after %v", at, midnight)
	}
}

func TestRestartedDaemonKeepsTheTimeOfTheOneBefore(t *testing.T) {
	ctx := context.Background()
	r := emailRunner(t, t.TempDir(), &fakeMailbox{})
	j := queuedJob(t, r, job.Posting{ExternalID: "no-channel", Company: "Acme", URL: "https://jobs.example.com/acme"}, "")
	planned := time.Now().Add(30 * time.Minute).Truncate(time.Second)
	if err := r.Store.SetNextApplication(ctx, planned); err != nil {
		t.Fatal(err)
	}
	stop := startDaemon(t, r)
	time.Sleep(200 * time.Millisecond)
	stop()
	if at := savedNextApplication(t, r.Store); !at.Equal(planned) {
		t.Errorf("next application at %v, want %v as before the restart", at, planned)
	}
	if got := stored(t, r.Store, j.ID); got.Status != job.StatusQueued {
		t.Errorf("the restarted daemon took the job at once: %s", got.Status)
	}
}

func TestPlannedApplicationAfterARestart(t *testing.T) {
	const minute = time.Minute
	for _, c := range []struct {
		what              string
		last, saved, want time.Duration
		dailyLimit        int
	}{
		{"the same interval", -5 * minute, 25 * minute, 25 * minute, 20},
		{"a shorter interval", -minute, 34 * minute, 19 * minute, 20},
		{"a raised limit, long after the last one", -3 * time.Hour, 10 * time.Hour, 0, 20},
		{"a raised limit, right after the last one", -minute, 10 * time.Hour, 19 * minute, 20},
		{"the limit of the day still reached", -minute, 10 * time.Hour, 0, 1},
		{"a last one in the future, after the clock was corrected", 72 * time.Hour, 73 * time.Hour, 0, 20},
		{"a saved time that has passed", -time.Hour, -10 * minute, 0, 20},
	} {
		ctx := context.Background()
		r := emailRunner(t, t.TempDir(), &fakeMailbox{})
		r.App.MinIntervalMinutes, r.App.MaxIntervalMinutes, r.App.MaxPerDay = 20, 30, c.dailyLimit
		now := time.Date(2026, 12, 13, 14, 0, 0, 0, time.UTC)
		clock := now.Add(c.last)
		r.Store.Now = func() time.Time { return clock }
		sent := queuedJob(t, r, job.Posting{ExternalID: "sent", Company: "Acme"}, "")
		id, err := r.Store.StartApplication(ctx, sent.ID, job.ChannelEmail, "acme")
		if err := errors.Join(err, r.Store.FinishApplication(ctx, id, sent.ID, job.StatusSubmitted, "sent"),
			r.Store.SetNextApplication(ctx, now.Add(c.saved))); err != nil {
			t.Fatal(err)
		}
		clock = now
		if got := r.plannedApplication(ctx).Sub(now); got != c.want {
			t.Errorf("%s: next application in %v, want %v", c.what, got, c.want)
		}
	}
}

func TestRestartedDaemonDropsATimeBeyondTheInterval(t *testing.T) {
	r := emailRunner(t, t.TempDir(), &fakeMailbox{})
	tomorrow := time.Now().Add(time.Duration(r.App.MaxIntervalMinutes)*time.Minute + time.Hour)
	if err := r.Store.SetNextApplication(context.Background(), tomorrow); err != nil {
		t.Fatal(err)
	}
	startDaemon(t, r)
	eventually(t, "the old time to go", func() bool { return !savedNextApplication(t, r.Store).After(time.Now()) })
}

func TestDaemonStoppedDuringAQueryEndsWithoutAnError(t *testing.T) {
	r := emailRunner(t, t.TempDir(), &fakeMailbox{})
	ctx, cancel := context.WithCancel(context.Background())
	r.Changed = func() bool { cancel(); return false }
	if err := r.Daemon(ctx); err != nil {
		t.Errorf("Daemon = %v, want nil once it is stopped", err)
	}
}

func TestPausedDaemonTakesNoJobWhenTheConfigurationChanges(t *testing.T) {
	ctx := context.Background()
	r := emailRunner(t, t.TempDir(), &fakeMailbox{})
	j := queuedJob(t, r, job.Posting{ExternalID: "no-channel", Company: "Acme", URL: "https://jobs.example.com/acme"}, "")
	if err := r.Store.PauseApplying(ctx); err != nil {
		t.Fatal(err)
	}
	checks := 0
	r.Changed = func() bool { checks++; return checks > 1 }
	if err := r.Daemon(ctx); !errors.Is(err, ErrRestart) {
		t.Errorf("Daemon = %v, want ErrRestart", err)
	}
	if got := stored(t, r.Store, j.ID); got.Status != job.StatusQueued {
		t.Errorf("the paused daemon took the job: %s", got.Status)
	}
}
