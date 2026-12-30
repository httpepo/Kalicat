package db

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"path/filepath"
	"slices"
	"testing"
	"time"

	"github.com/httpepo/kalico/internal/job"
)

func engineCard(t *testing.T, s *Store, company string, outcome job.Status, detail string) (int64, *job.Job) {
	t.Helper()
	ctx := context.Background()
	j := &job.Job{Posting: job.Posting{Source: "himalayas", ExternalID: company, Company: company, Title: "iOS Engineer",
		URL: "https://jobs.example.com/" + job.CompanyKey(company)}, Status: job.StatusQueued}
	if err := s.InsertJob(ctx, j); err != nil {
		t.Fatal(err)
	}
	id, err := s.StartApplication(ctx, j.ID, job.ChannelEmail, j.CompanyKey)
	if err == nil {
		err = s.FinishApplication(ctx, id, j.ID, outcome, detail)
	}
	if err != nil {
		t.Fatal(err)
	}
	return id, j
}

func handCard(t *testing.T, s *Store, a AppliedByHand) int64 {
	t.Helper()
	id, err := s.AddCard(context.Background(), a)
	if err != nil {
		t.Fatal(err)
	}
	return id
}

func cardsByID(t *testing.T, s *Store) map[int64]Card {
	t.Helper()
	cards, err := s.Cards(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	byID := map[int64]Card{}
	for _, c := range cards {
		byID[c.ID] = c
	}
	return byID
}

func dumpTable(t *testing.T, s *Store, table string) string {
	t.Helper()
	rows, err := s.SQL().Query(`SELECT * FROM ` + table + ` ORDER BY 1`)
	if err != nil {
		t.Fatal(err)
	}
	defer rows.Close()
	columns, err := rows.Columns()
	if err != nil {
		t.Fatal(err)
	}
	out := fmt.Sprintln(columns)
	for rows.Next() {
		values, dest := make([]any, len(columns)), make([]any, len(columns))
		for i := range values {
			dest[i] = &values[i]
		}
		if err := rows.Scan(dest...); err != nil {
			t.Fatal(err)
		}
		out += fmt.Sprintln(values)
	}
	if err := rows.Err(); err != nil {
		t.Fatal(err)
	}
	return out
}

func TestMigrationPutsExistingApplicationsOnTheBoard(t *testing.T) {
	ctx := context.Background()
	path := filepath.Join(t.TempDir(), "jobs.db")
	old, err := sql.Open("sqlite", path)
	if err != nil {
		t.Fatal(err)
	}
	exec := func(stmt string, args ...any) {
		t.Helper()
		if _, err := old.ExecContext(ctx, stmt, args...); err != nil {
			t.Fatalf("%s: %v", stmt, err)
		}
	}
	exec(`CREATE TABLE schema_migrations (version INTEGER PRIMARY KEY, applied_at INTEGER NOT NULL)`)
	for i, name := range []string{"0001_init.sql", "0002_requeues.sql", "0003_reopens.sql"} {
		body, err := migrationFiles.ReadFile("migrations/" + name)
		if err != nil {
			t.Fatal(err)
		}
		for _, stmt := range splitStatements(string(body)) {
			exec(stmt)
		}
		exec(`INSERT INTO schema_migrations (version, applied_at) VALUES (?, 0)`, i+1)
	}
	exec(`INSERT INTO jobs (id, source, external_id, company, title, first_seen_at, last_seen_at, status, updated_at) VALUES
		(1, 'lever', 'a', 'Acme', 'iOS Engineer', 0, 0, 'SUBMITTED', 0),
		(2, 'ashby', 'b', 'Beta', 'Senior iOS Engineer', 0, 0, 'CONFIRMED', 0),
		(3, 'ashby', 'c', 'Gamma', 'Mobile Engineer', 0, 0, 'FAILED', 0)`)
	exec(`INSERT INTO applications (id, job_id, channel, status, detail, company_key, started_at, finished_at, confirmed_at) VALUES
		(1, 1, 'lever', 'SUBMITTED', 'confirmed on page', 'acme', 100, 110, NULL),
		(2, 2, 'ashby', 'CONFIRMED', 'confirmed on page', 'beta', 200, 210, 220),
		(3, 3, 'ashby', 'FAILED', 'submit button not found', 'gamma', 300, 310, NULL)`)
	if err := old.Close(); err != nil {
		t.Fatal(err)
	}

	s, err := Open(ctx, path)
	if err != nil {
		t.Fatal(err)
	}
	s.Now = func() time.Time { return time.Unix(300, 0) }
	cards, err := s.Cards(ctx)
	if err != nil {
		t.Fatal(err)
	}
	want := []Card{
		{ID: 2, JobID: 2, Company: "Beta", Title: "Senior iOS Engineer", Channel: "ashby", Column: job.ColumnConfirmed,
			AppliedAt: time.Unix(200, 0), ConfirmedAt: time.Unix(220, 0)},
		{ID: 1, JobID: 1, Company: "Acme", Title: "iOS Engineer", Channel: "lever", Column: job.ColumnSent, AppliedAt: time.Unix(100, 0)},
	}
	if !slices.Equal(cards, want) {
		t.Errorf("board after the migration:\n got %+v\nwant %+v", cards, want)
	}
	if err := s.MoveCard(ctx, 1, job.ColumnInterview); err != nil {
		t.Fatal(err)
	}
	if err := s.SetCardNote(ctx, 1, "Call on Thursday"); err != nil {
		t.Fatal(err)
	}
	tables := []string{"applications", "jobs", "schema_migrations"}
	before := map[string]string{}
	for _, table := range tables {
		before[table] = dumpTable(t, s, table)
	}
	if err := s.Close(); err != nil {
		t.Fatal(err)
	}

	again, err := Open(ctx, path)
	if err != nil {
		t.Fatalf("second open: %v", err)
	}
	defer again.Close()
	for _, table := range tables {
		if after := dumpTable(t, again, table); after != before[table] {
			t.Errorf("the second open changed %s:\nbefore:\n%s\nafter:\n%s", table, before[table], after)
		}
	}
}

func TestCardsMovedBeforeTheMoveHadADateGetAMonth(t *testing.T) {
	ctx := context.Background()
	path := filepath.Join(t.TempDir(), "jobs.db")
	s, err := Open(ctx, path)
	if err != nil {
		t.Fatal(err)
	}
	moved, _ := engineCard(t, s, "Acme", job.StatusSubmitted, "sent by e-mail")
	untouched, _ := engineCard(t, s, "Beta", job.StatusSubmitted, "sent by e-mail")
	for _, stmt := range []string{
		`UPDATE applications SET started_at = 0`,
		`UPDATE applications SET stage = 'interview' WHERE company_key = 'acme'`,
		`ALTER TABLE applications DROP COLUMN staged_at`,
		`DELETE FROM schema_migrations WHERE version = 6`,
	} {
		if _, err := s.SQL().ExecContext(ctx, stmt); err != nil {
			t.Fatal(err)
		}
	}
	s.Close()
	if s, err = Open(ctx, path); err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	updated := time.Now()
	for _, c := range []struct {
		id      int64
		days    int
		column  job.Column
		expired bool
	}{
		{untouched, 0, job.ColumnClosed, true},
		{moved, 0, job.ColumnInterview, false},
		{moved, 27, job.ColumnInterview, false},
		{moved, 32, job.ColumnClosed, true},
	} {
		s.Now = func() time.Time { return updated.AddDate(0, 0, c.days) }
		if got := cardsByID(t, s)[c.id]; got.Column != c.column || got.Expired != c.expired {
			t.Errorf("%s, %d days after the update: %s, expired %v; want %s, %v", got.Company, c.days, got.Column, got.Expired, c.column, c.expired)
		}
	}
}

type news func(t *testing.T, s *Store, c Card)

func placed(to job.Column) news {
	return func(t *testing.T, s *Store, c Card) {
		t.Helper()
		if err := s.MoveCard(context.Background(), c.ID, to); err != nil {
			t.Fatal(err)
		}
	}
}

func answeredWith(kind job.ReplyKind) news {
	return func(t *testing.T, s *Store, c Card) {
		t.Helper()
		saveReply(t, s, Reply{MessageID: c.Company + string(kind), ApplicationID: c.ID, Kind: kind, ReceivedAt: s.Now()})
	}
}

func confirmed(t *testing.T, s *Store, c Card) {
	t.Helper()
	if err := s.ConfirmApplication(context.Background(), c.ID, c.JobID); err != nil {
		t.Fatal(err)
	}
}

func noted(t *testing.T, s *Store, c Card) {
	t.Helper()
	if err := s.SetCardNote(context.Background(), c.ID, "Call Ana"); err != nil {
		t.Fatal(err)
	}
}

func TestACardExpiresAMonthAfterItsLastNews(t *testing.T) {
	sent := time.Date(2026, 11, 26, 12, 0, 0, 0, time.UTC)
	answered := time.Date(2026, 12, 10, 12, 0, 0, 0, time.UTC)
	fromSent, fromNews := time.Date(2026, 12, 26, 12, 0, 0, 0, time.UTC), time.Date(2027, 1, 10, 12, 0, 0, 0, time.UTC)
	for name, c := range map[string]struct {
		news    news
		column  job.Column
		lastDay time.Time
		expires bool
	}{
		"no news":                {func(*testing.T, *Store, Card) {}, job.ColumnSent, fromSent, true},
		"a note":                 {noted, job.ColumnSent, fromSent, true},
		"an unrelated e-mail":    {answeredWith(job.ReplyOther), job.ColumnSent, fromSent, true},
		"a confirmation":         {confirmed, job.ColumnConfirmed, fromNews, true},
		"an invitation":          {answeredWith(job.ReplyInterview), job.ColumnInterview, fromNews, true},
		"an offer":               {answeredWith(job.ReplyOffer), job.ColumnOffer, fromNews, true},
		"moved to its own place": {placed(job.ColumnSent), job.ColumnSent, fromNews, true},
		"moved to interview":     {placed(job.ColumnInterview), job.ColumnInterview, fromNews, true},
		"a refusal":              {answeredWith(job.ReplyRejection), job.ColumnClosed, fromNews, false},
		"closed by the user":     {placed(job.ColumnClosed), job.ColumnClosed, fromNews, false},
	} {
		t.Run(name, func(t *testing.T) {
			s, now := newStore(t)
			*now = sent
			id, _ := engineCard(t, s, "Acme", job.StatusSubmitted, "sent by e-mail")
			*now = answered
			c.news(t, s, cardsByID(t, s)[id])
			*now = c.lastDay
			if got := cardsByID(t, s)[id]; got.Column != c.column || got.Expired {
				t.Errorf("a month after: %s, expired %v; want %s", got.Column, got.Expired, c.column)
			}
			*now = c.lastDay.Add(time.Second)
			if got := cardsByID(t, s)[id]; got.Column != job.ColumnClosed || got.Expired != c.expires {
				t.Errorf("past a month: %s, expired %v; want closed, expired %v", got.Column, got.Expired, c.expires)
			}
		})
	}
}

func TestNewsBringsAnExpiredCardBack(t *testing.T) {
	for name, c := range map[string]struct {
		placed  job.Column
		news    news
		column  job.Column
		expired bool
	}{
		"a note does not":                {"", noted, job.ColumnClosed, true},
		"an unrelated e-mail does not":   {"", answeredWith(job.ReplyOther), job.ColumnClosed, true},
		"a late confirmation":            {"", confirmed, job.ColumnConfirmed, false},
		"a late invitation":              {"", answeredWith(job.ReplyInterview), job.ColumnInterview, false},
		"a late refusal":                 {"", answeredWith(job.ReplyRejection), job.ColumnClosed, false},
		"the user":                       {"", placed(job.ColumnConfirmed), job.ColumnConfirmed, false},
		"the user closes it":             {"", placed(job.ColumnClosed), job.ColumnClosed, false},
		"an offer after an interview":    {job.ColumnInterview, answeredWith(job.ReplyOffer), job.ColumnInterview, false},
		"a refusal after an interview":   {job.ColumnInterview, answeredWith(job.ReplyRejection), job.ColumnClosed, false},
		"a new date after an interview":  {job.ColumnInterview, placed(job.ColumnInterview), job.ColumnInterview, false},
		"a confirmation after one moved": {job.ColumnOffer, confirmed, job.ColumnOffer, false},
	} {
		t.Run(name, func(t *testing.T) {
			s, now := newStore(t)
			id, _ := engineCard(t, s, "Acme", job.StatusSubmitted, "sent by e-mail")
			if c.placed != "" {
				placed(c.placed)(t, s, Card{ID: id})
			}
			*now = now.AddDate(0, 2, 0)
			if got := cardsByID(t, s)[id]; got.Column != job.ColumnClosed || !got.Expired {
				t.Fatalf("after two silent months: %s, expired %v", got.Column, got.Expired)
			}
			c.news(t, s, cardsByID(t, s)[id])
			if got := cardsByID(t, s)[id]; got.Column != c.column || got.Expired != c.expired {
				t.Errorf("%s, expired %v; want %s, %v", got.Column, got.Expired, c.column, c.expired)
			}
		})
	}
}

func TestAnOldApplicationAddedNowExpiresUnlessTheUserPlacesIt(t *testing.T) {
	s, now := newStore(t)
	applied := now.AddDate(0, -2, 0)
	for _, c := range []struct {
		stage   job.Column
		column  job.Column
		expired bool
	}{
		{"", job.ColumnClosed, true},
		{job.ColumnInterview, job.ColumnInterview, false},
		{job.ColumnClosed, job.ColumnClosed, false},
	} {
		id := handCard(t, s, AppliedByHand{Company: "Acme", Title: "iOS Engineer", Stage: c.stage, AppliedAt: applied})
		if got := cardsByID(t, s)[id]; got.Column != c.column || got.Expired != c.expired {
			t.Errorf("added in %q: %s, expired %v; want %s, %v", c.stage, got.Column, got.Expired, c.column, c.expired)
		}
	}
}

func TestConfirmationMovesOnlyTheCardsTheUserLeftAlone(t *testing.T) {
	ctx := context.Background()
	s, now := newStore(t)
	for _, c := range []struct{ placed, before, after job.Column }{
		{"", job.ColumnSent, job.ColumnConfirmed},
		{job.ColumnSent, job.ColumnSent, job.ColumnSent},
		{job.ColumnConfirmed, job.ColumnConfirmed, job.ColumnConfirmed},
		{job.ColumnInterview, job.ColumnInterview, job.ColumnInterview},
		{job.ColumnOffer, job.ColumnOffer, job.ColumnOffer},
		{job.ColumnClosed, job.ColumnClosed, job.ColumnClosed},
	} {
		id, j := engineCard(t, s, "Company "+string(c.placed), job.StatusSubmitted, "sent by e-mail")
		if c.placed != "" {
			if err := s.MoveCard(ctx, id, c.placed); err != nil {
				t.Fatal(err)
			}
		}
		if got := cardsByID(t, s)[id]; got.Column != c.before || !got.ConfirmedAt.IsZero() {
			t.Errorf("placed in %q: %s, confirmed at %v before the e-mail; want %s", c.placed, got.Column, got.ConfirmedAt, c.before)
		}
		if err := s.ConfirmApplication(ctx, id, j.ID); err != nil {
			t.Fatal(err)
		}
		if got := cardsByID(t, s)[id]; got.Column != c.after || !got.ConfirmedAt.Equal(*now) {
			t.Errorf("placed in %q: %s, confirmed at %v after the e-mail; want %s", c.placed, got.Column, got.ConfirmedAt, c.after)
		}
	}
}

func TestEditingACardLeavesTheEnginesFactsAlone(t *testing.T) {
	ctx := context.Background()
	s, now := newStore(t)
	id, j := engineCard(t, s, "Acme", job.StatusSubmitted, "sent by e-mail")
	*now = now.Add(time.Hour)
	if err := s.MoveCard(ctx, id, job.ColumnClosed); err != nil {
		t.Fatal(err)
	}
	for _, note := range []string{"Call on Thursday", "Refused after the call"} {
		if err := s.SetCardNote(ctx, id, note); err != nil {
			t.Fatal(err)
		}
		if got := cardsByID(t, s)[id]; got.Note != note || got.Column != job.ColumnClosed {
			t.Errorf("card = %+v, want the note %q in closed", got, note)
		}
	}
	if err := s.SetCardNote(ctx, id, ""); err != nil {
		t.Fatal(err)
	}
	if got := cardsByID(t, s)[id]; got.Note != "" {
		t.Errorf("note = %q after clearing it", got.Note)
	}
	sent := now.Add(-time.Hour)
	if n, err := s.SubmittedSince(ctx, sent); err != nil || n != 1 {
		t.Errorf("SubmittedSince = %d, %v; want 1", n, err)
	}
	if last, ok, err := s.LastSubmissionTo(ctx, "acme"); err != nil || !ok || !last.Equal(sent) {
		t.Errorf("LastSubmissionTo = %v %v %v; want %v", last, ok, err, sent)
	}
	if pending, err := s.PendingConfirmations(ctx, sent); err != nil || len(pending) != 1 || pending[0].ID != id {
		t.Errorf("PendingConfirmations = %+v, %v; want the closed card too", pending, err)
	}
	if got, err := s.GetJob(ctx, j.ID); err != nil || got.Status != job.StatusSubmitted {
		t.Errorf("job = %+v, %v; want SUBMITTED", got, err)
	}
}

func TestOnlyCardsOnTheBoardCanBeEdited(t *testing.T) {
	ctx := context.Background()
	s, _ := newStore(t)
	failed, _ := engineCard(t, s, "Acme", job.StatusFailed, "submit button not found")
	engineCard(t, s, "Beta", job.StatusSubmitted, "sent by e-mail")
	before := dumpTable(t, s, "applications")
	for _, id := range []int64{failed, 99} {
		if _, ok := cardsByID(t, s)[id]; ok {
			t.Errorf("application #%d is on the board", id)
		}
		for name, err := range map[string]error{
			"MoveCard":    s.MoveCard(ctx, id, job.ColumnOffer),
			"SetCardNote": s.SetCardNote(ctx, id, "x"),
			"RemoveCard":  s.RemoveCard(ctx, id),
		} {
			if !errors.Is(err, ErrNotOnBoard) {
				t.Errorf("%s(%d) = %v, want ErrNotOnBoard", name, id, err)
			}
		}
	}
	if after := dumpTable(t, s, "applications"); after != before {
		t.Errorf("refused edits changed the applications:\nbefore:\n%s\nafter:\n%s", before, after)
	}
}

func TestAddCardCountsForTheCooldownAndNotForTheDailyCap(t *testing.T) {
	ctx := context.Background()
	s, now := newStore(t)
	applied := now.Add(-30 * time.Hour)
	id := handCard(t, s, AppliedByHand{Company: "Acme, Inc.", Title: "iOS Engineer", Link: "https://jobs.example.com/acme",
		Note: "Sent through a friend", Stage: job.ColumnInterview, AppliedAt: applied})
	twin := handCard(t, s, AppliedByHand{Company: "Acme, Inc.", Title: "iOS Engineer", AppliedAt: *now})
	cards := cardsByID(t, s)
	got := cards[id]
	want := Card{ID: id, JobID: got.JobID, Company: "Acme, Inc.", Title: "iOS Engineer", Link: "https://jobs.example.com/acme",
		Channel: job.ChannelManual, Column: job.ColumnInterview, Note: "Sent through a friend", AppliedAt: got.AppliedAt, AddedByHand: true}
	if got != want || !got.AppliedAt.Equal(applied) {
		t.Errorf("card = %+v, want %+v applied at %v", got, want, applied)
	}
	if got := cards[twin]; got.Column != job.ColumnSent || got.JobID == cards[id].JobID {
		t.Errorf("second application = %+v, want its own job, in sent", got)
	}
	if err := s.RemoveCard(ctx, twin); err != nil {
		t.Fatal(err)
	}
	if last, ok, err := s.LastSubmissionTo(ctx, job.CompanyKey("ACME")); err != nil || !ok || !last.Equal(applied) {
		t.Errorf("LastSubmissionTo = %v %v %v; want %v", last, ok, err, applied)
	}
	if n, err := s.SubmittedSince(ctx, applied.Add(-time.Hour)); err != nil || n != 0 {
		t.Errorf("SubmittedSince = %d, %v; want 0", n, err)
	}
	engineCard(t, s, "Beta", job.StatusSubmitted, "sent by e-mail")
	if n, err := s.SubmittedSince(ctx, applied.Add(-time.Hour)); err != nil || n != 1 {
		t.Errorf("SubmittedSince = %d, %v; want the engine's application alone", n, err)
	}
}

func TestACardOfAnEarlierKalicoBehavesLikeOneTheEngineSent(t *testing.T) {
	ctx := context.Background()
	s, now := newStore(t)
	applied, confirmed := now.Add(-48*time.Hour), now.Add(-47*time.Hour)
	id := handCard(t, s, AppliedByHand{Company: "Acme", Title: "iOS Engineer", Channel: job.ATSGreenhouse,
		AppliedAt: applied, ConfirmedAt: confirmed})
	if got := cardsByID(t, s)[id]; got.Channel != job.ATSGreenhouse || got.Column != job.ColumnConfirmed ||
		!got.ConfirmedAt.Equal(confirmed) || !got.AddedByHand {
		t.Errorf("card = %+v, want it confirmed through greenhouse", got)
	}
	if n, err := s.SubmittedSince(ctx, applied); err != nil || n != 1 {
		t.Errorf("SubmittedSince = %d, %v; want 1", n, err)
	}
	if pending, err := s.PendingConfirmations(ctx, applied); err != nil || len(pending) != 0 {
		t.Errorf("PendingConfirmations = %+v, %v; want none", pending, err)
	}
	if _, err := s.SaveReply(ctx, Reply{MessageID: "1", ApplicationID: id, Kind: job.ReplyInterview, ReceivedAt: *now}); err != nil {
		t.Fatal(err)
	}
	if got := cardsByID(t, s)[id]; got.Column != job.ColumnInterview {
		t.Errorf("column = %s after an invitation, want interview", got.Column)
	}
	if err := s.RemoveCard(ctx, id); err != nil {
		t.Error(err)
	}
}

func TestAddAndRemoveAreAllOrNothing(t *testing.T) {
	ctx := context.Background()
	s, now := newStore(t)
	id := handCard(t, s, AppliedByHand{Company: "Acme", Title: "iOS Engineer", AppliedAt: *now})
	jobs, applications := dumpTable(t, s, "jobs"), dumpTable(t, s, "applications")
	for _, trigger := range []string{
		`CREATE TRIGGER no_application BEFORE INSERT ON applications BEGIN SELECT RAISE(ABORT, 'disk error'); END`,
		`CREATE TRIGGER no_delete BEFORE DELETE ON jobs BEGIN SELECT RAISE(ABORT, 'disk error'); END`,
	} {
		if _, err := s.SQL().ExecContext(ctx, trigger); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := s.AddCard(ctx, AppliedByHand{Company: "Beta", Title: "iOS Engineer", AppliedAt: *now}); err == nil {
		t.Error("AddCard worked without its application")
	}
	if err := s.RemoveCard(ctx, id); err == nil {
		t.Error("RemoveCard worked without deleting the job")
	}
	if after := dumpTable(t, s, "jobs"); after != jobs {
		t.Errorf("jobs changed:\nbefore:\n%s\nafter:\n%s", jobs, after)
	}
	if after := dumpTable(t, s, "applications"); after != applications {
		t.Errorf("applications changed:\nbefore:\n%s\nafter:\n%s", applications, after)
	}
}

func TestRemoveCardTakesOnlyTheOnesAddedByHand(t *testing.T) {
	ctx := context.Background()
	s, now := newStore(t)
	sent, _ := engineCard(t, s, "Acme", job.StatusSubmitted, "sent by e-mail")
	found := &job.Job{Posting: job.Posting{Source: "himalayas", ExternalID: "beta", Company: "Beta", Title: "iOS Engineer"},
		Status: job.StatusSkippedDomain}
	if err := s.InsertJob(ctx, found); err != nil {
		t.Fatal(err)
	}
	if err := s.MarkApplied(ctx, found.ID, "applied by hand"); err != nil {
		t.Fatal(err)
	}
	jobs, applications := dumpTable(t, s, "jobs"), dumpTable(t, s, "applications")
	marked := int64(0)
	for id, c := range cardsByID(t, s) {
		if c.AddedByHand {
			t.Errorf("%s counts as added by hand", c.Company)
		}
		if c.JobID == found.ID {
			marked = id
		}
	}
	for _, id := range []int64{sent, marked} {
		if err := s.RemoveCard(ctx, id); !errors.Is(err, ErrNotAddedByHand) {
			t.Errorf("RemoveCard(%d) = %v, want ErrNotAddedByHand", id, err)
		}
	}
	byHand := handCard(t, s, AppliedByHand{Company: "Gamma", Title: "iOS Engineer", AppliedAt: *now})
	if err := s.ConfirmApplication(ctx, byHand, cardsByID(t, s)[byHand].JobID); err != nil {
		t.Fatal(err)
	}
	if err := s.RemoveCard(ctx, byHand); err != nil {
		t.Fatal(err)
	}
	if after := dumpTable(t, s, "jobs"); after != jobs {
		t.Errorf("jobs after the removal:\nwant:\n%s\ngot:\n%s", jobs, after)
	}
	if after := dumpTable(t, s, "applications"); after != applications {
		t.Errorf("applications after the removal:\nwant:\n%s\ngot:\n%s", applications, after)
	}
}

func TestRemoveCardGivesBackThePostingsMergedIntoIt(t *testing.T) {
	ctx := context.Background()
	s, now := newStore(t)
	const unconfirmed = "unconfirmed after submit: no confirmation after submit"
	fresh := &job.Job{Posting: job.Posting{Source: "lever", ExternalID: "fresh", Company: "Acme", Title: "iOS Engineer"},
		Status: job.StatusNew}
	if err := s.InsertJob(ctx, fresh); err != nil {
		t.Fatal(err)
	}
	_, failed := engineCard(t, s, "Acme Labs", job.StatusFailed, unconfirmed)
	sent, submitted := engineCard(t, s, "Acme Group", job.StatusSubmitted, "sent by e-mail")
	id := handCard(t, s, AppliedByHand{Company: "Acme", Title: "iOS Engineer", AppliedAt: *now})
	byHand, err := s.GetJob(ctx, cardsByID(t, s)[id].JobID)
	if err != nil {
		t.Fatal(err)
	}
	merged := []*job.Job{fresh, failed, submitted}
	for _, j := range merged {
		if err := s.MarkDuplicate(ctx, j, byHand); err != nil {
			t.Fatal(err)
		}
	}
	if c, ok := cardsByID(t, s)[sent]; !ok || c.Column != job.ColumnSent {
		t.Errorf("the card of a DUPLICATE job = %+v, %v; want it on the board", c, ok)
	}
	if err := s.RemoveCard(ctx, id); err != nil {
		t.Fatal(err)
	}
	for i, want := range []struct {
		status job.Status
		reason string
	}{{job.StatusNew, ""}, {job.StatusFailed, unconfirmed}, {job.StatusSubmitted, "sent by e-mail"}} {
		got, err := s.GetJob(ctx, merged[i].ID)
		if err != nil {
			t.Fatal(err)
		}
		if got.Status != want.status || got.Reason != want.reason || got.CanonicalID != 0 {
			t.Errorf("%s: %s %q of #%d; want %s %q", got.Company, got.Status, got.Reason, got.CanonicalID, want.status, want.reason)
		}
	}
	if c, ok := cardsByID(t, s)[sent]; !ok || c.Company != "Acme Group" {
		t.Errorf("the engine's card after the removal = %+v, %v", c, ok)
	}
}
