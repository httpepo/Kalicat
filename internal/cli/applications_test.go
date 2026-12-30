package cli

import (
	"bytes"
	"encoding/json"
	"io"
	"log/slog"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/spf13/cobra"

	"github.com/httpepo/kalico/internal/app"
	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/db"
	"github.com/httpepo/kalico/internal/job"
)

func boardFixture(t *testing.T) *app.App {
	t.Helper()
	check := func(err error) {
		t.Helper()
		if err != nil {
			t.Fatal(err)
		}
	}
	dir := project(t)
	rules, err := os.ReadFile(filepath.Join(dir, "config", "profile_rules.example.yaml"))
	check(err)
	check(os.WriteFile(filepath.Join(dir, "config", "profile_rules.yaml"), rules, 0o644))
	t.Chdir(dir)
	ctx := t.Context()
	a, err := app.Open(ctx, "config", config.Needs{}, slog.New(slog.DiscardHandler))
	check(err)
	t.Cleanup(func() { a.Close() })

	now := mustTime(t, "2026-12-13T18:00:00Z")
	clock := now
	a.Store.Now = func() time.Time { return clock }
	found := func(ago time.Duration, status job.Status, p job.Posting, resume string) *job.Job {
		t.Helper()
		clock, p.ExternalID = now.Add(-ago), p.Company
		j := &job.Job{Posting: p, Status: status, ResumePath: resume}
		check(a.Store.InsertJob(ctx, j))
		return j
	}
	apply := func(ago time.Duration, outcome job.Status, p job.Posting, resume string) (id, jobID int64) {
		t.Helper()
		j := found(ago, job.StatusQueued, p, resume)
		id, err := a.Store.StartApplication(ctx, j.ID, firstNonEmpty(p.ATS, job.ChannelEmail), j.CompanyKey)
		check(err)
		check(a.Store.FinishApplication(ctx, id, j.ID, outcome, "outcome of the attempt"))
		return id, j.ID
	}
	confirm := func(id, jobID int64, after time.Duration) {
		t.Helper()
		clock = clock.Add(after)
		check(a.Store.ConfirmApplication(ctx, id, jobID))
	}
	answered := func(id int64, ago time.Duration, kind job.ReplyKind, sender, subject string) {
		t.Helper()
		_, err := a.Store.SaveReply(ctx, db.Reply{MessageID: subject, ApplicationID: id, Kind: kind, Subject: subject,
			Sender: sender, ReceivedAt: now.Add(-ago)})
		check(err)
	}
	edit := func(id int64, to job.Column, note string) {
		t.Helper()
		check(a.Store.MoveCard(ctx, id, to))
		check(a.Store.SetCardNote(ctx, id, note))
	}

	vela := found(200*time.Hour, job.StatusSkippedDomain, job.Posting{Source: "himalayas", Company: "Vela Robotics",
		Title: "iOS Engineer", Location: "Berlin", URL: "https://jobs.example.com/vela"}, "")
	fable, fableJob := apply(190*time.Hour, job.StatusSubmitted, job.Posting{Source: "hackernews", Company: "Fable Audio",
		Title: "Senior iOS Engineer", Location: "Remote", URL: "https://news.example.com/item?id=1&p=2",
		ApplyEmail: "jobs@fable.example.com"}, "data/resumes/Fable_Audio_Senior_iOS_Engineer.pdf")
	confirm(fable, fableJob, 7*time.Minute)
	edit(fable, job.ColumnOffer, "Proposta por e-mail")
	answered(fable, 20*time.Hour, job.ReplyOffer, "Nina Prado <nina@fable.example.com>", "Your offer from Fable Audio")
	apply(150*time.Hour, job.StatusFailed, job.Posting{Source: "ashby", ATS: "ashby", Company: "Pinhole Cameras",
		Title: "iOS Camera Engineer", URL: "https://jobs.example.com/pinhole"}, "data/resumes/Pinhole_Cameras_iOS_Camera_Engineer.pdf")
	orchard, _ := apply(120*time.Hour, job.StatusSubmitted, job.Posting{Source: "greenhouse", ATS: "greenhouse", Company: "Orchard Labs",
		Title: "Senior Swift Engineer", Location: "Lisbon, Portugal", ApplyURL: "https://jobs.example.com/orchard/apply"},
		"data/resumes/Orchard_Labs_Senior_Swift_Engineer.pdf")
	edit(orchard, job.ColumnInterview, "Conversa com a Marta na quinta, 14h\nLevar o portfólio")
	tidewater, tidewaterJob := apply(26*time.Hour, job.StatusSubmitted, job.Posting{Source: "ashby", ATS: "ashby",
		Company: "Tidewater Maps", Title: "iOS Engineer, Offline", Location: "Remote - Europe", URL: "https://jobs.example.com/tidewater",
		ApplyURL: "https://jobs.example.com/tidewater/apply"}, "data/resumes/Tidewater_Maps_iOS_Engineer_Offline.pdf")
	confirm(tidewater, tidewaterJob, 42*time.Minute)
	answered(tidewater, 25*time.Hour, job.ReplyOther, "Tidewater Maps <no-reply@ats.example.com>", "Thank you for applying")
	quill, _ := apply(3*time.Hour, job.StatusSubmitted, job.Posting{Source: "lever", ATS: "lever", Company: "Quill & Co",
		Title: "Mobile Engineer (iOS)", Location: "Remote", URL: "https://jobs.example.com/quill"},
		"data/resumes/Quill_Co_Mobile_Engineer_iOS.pdf")
	answered(quill, 40*time.Minute, job.ReplyInterview, "Marta Reis <marta@quill.example.com>", "Can we talk on Thursday?")
	clock = now.Add(-time.Hour)
	check(a.Store.MarkApplied(ctx, vela.ID, markedByHand))
	clock = now
	brisa, err := addFlags{company: "Brisa Energia", title: "Desenvolvedor iOS", date: "2026-12-01", column: "closed"}.parse(boardNow(a))
	check(err)
	byHand, err := a.Store.AddCard(ctx, brisa)
	check(err)
	answered(byHand, 30*time.Hour, job.ReplyRejection, "Brisa Energia <rh@brisa.example.com>", "Retorno sobre a sua candidatura")
	cobalt, cobaltJob := apply(40*24*time.Hour, job.StatusSubmitted, job.Posting{Source: "greenhouse", ATS: "greenhouse",
		Company: "Cobalt Notes", Title: "Senior iOS Engineer", Location: "Remote", URL: "https://jobs.example.com/cobalt"},
		"data/resumes/Cobalt_Notes_Senior_iOS_Engineer.pdf")
	confirm(cobalt, cobaltJob, 5*time.Minute)
	clock = now
	return a
}

func printBoard(t *testing.T, a *app.App, asJSON bool) []byte {
	t.Helper()
	cmd := &cobra.Command{}
	var out bytes.Buffer
	cmd.SetOut(&out)
	cmd.SetContext(t.Context())
	if err := printApplications(cmd, a, asJSON); err != nil {
		t.Fatal(err)
	}
	return out.Bytes()
}

func TestApplicationsJSON(t *testing.T) {
	golden(t, "applications.golden.json", printBoard(t, boardFixture(t), true))
}

func TestApplicationsTableHasALinePerCard(t *testing.T) {
	var got []string
	for line := range strings.Lines(string(printBoard(t, boardFixture(t), false))) {
		got = append(got, strings.Join(strings.Fields(line), " "))
	}
	want := []string{
		"ID COLUMN AGE COMPANY TITLE CHANNEL NOTE",
		"6 sent 1h00m Vela Robotics iOS Engineer manual",
		"5 interview 3h00m Quill & Co Mobile Engineer (iOS) lever",
		"4 confirmed 1d2h Tidewater Maps iOS Engineer, Offline ashby",
		"3 interview 5d0h Orchard Labs Senior Swift Engineer greenhouse Conversa com a Marta na quinta, 14h Levar o portfólio",
		"1 offer 7d22h Fable Audio Senior iOS Engineer email Proposta por e-mail",
		"7 closed 12d15h Brisa Energia Desenvolvedor iOS manual",
		"8 closed (expired) 40d0h Cobalt Notes Senior iOS Engineer greenhouse",
	}
	if !slices.Equal(got, want) {
		t.Errorf("table:\n%s\nwant:\n%s", strings.Join(got, "\n"), strings.Join(want, "\n"))
	}
}

func applications(t *testing.T, dir string, stdin io.Reader, args ...string) (string, error) {
	t.Helper()
	t.Chdir(dir)
	root := newRootCmd()
	var out bytes.Buffer
	root.SetIn(stdin)
	root.SetOut(&out)
	root.SetErr(io.Discard)
	root.SetArgs(append([]string{"applications"}, args...))
	err := root.ExecuteContext(t.Context())
	return out.String(), err
}

func boardOf(t *testing.T, dir string) []db.Card {
	t.Helper()
	out, err := applications(t, dir, strings.NewReader(""), "--json")
	if err != nil {
		t.Fatalf("applications --json: %v", err)
	}
	var r applicationsReport
	if err := json.Unmarshal([]byte(out), &r); err != nil {
		t.Fatalf("applications --json printed %q: %v", out, err)
	}
	if r.Schema != 1 || r.CooldownDays != 120 || r.Applications == nil {
		t.Errorf("applications --json = %s, want schema 1, 120 days and a list", out)
	}
	return r.Applications
}

func TestApplicationsAreEditedFromTheCommandLine(t *testing.T) {
	dir := project(t)
	must := func(stdin string, args ...string) string {
		t.Helper()
		out, err := applications(t, dir, strings.NewReader(stdin), args...)
		if err != nil {
			t.Fatalf("applications %s: %v", strings.Join(args, " "), err)
		}
		return out
	}
	if cards := boardOf(t, dir); len(cards) != 0 {
		t.Fatalf("board of a new project = %+v", cards)
	}
	if out := must(""); out != "no applications yet\n" {
		t.Errorf("empty board = %q", out)
	}
	if out := must("  Sent through Ana\nWait a week \n", "add", "--company", " Acme ", "--title", " iOS Engineer ",
		"--link", "https://jobs.example.com/acme", "--date", "2026-01-05", "--column", "interview"); out != "1\n" {
		t.Errorf("add printed %q, want the application id alone", out)
	}
	must("", "add", "--company", "Beta", "--title", "Mobile Engineer")
	cards := boardOf(t, dir)
	if len(cards) != 2 || cards[0].Company != "Beta" || cards[0].Column != job.ColumnSent || cards[0].Note != "" || cards[0].Link != "" ||
		time.Since(cards[0].AppliedAt) > time.Hour {
		t.Fatalf("board = %+v, want Beta first, in sent, applied to now", cards)
	}
	if c := cards[1]; c.ID != 1 || c.Company != "Acme" || c.Title != "iOS Engineer" || c.Link != "https://jobs.example.com/acme" ||
		c.Column != job.ColumnInterview || c.Note != "Sent through Ana\nWait a week" || c.AppliedAt.Format(time.DateOnly) != "2026-01-05" ||
		c.Channel != job.ChannelManual || !c.AddedByHand {
		t.Errorf("card = %+v", c)
	}
	must("", "move", "1", "offer")
	must("Answer by Friday\n", "note", "1")
	if c := boardOf(t, dir)[1]; c.Column != job.ColumnOffer || c.Note != "Answer by Friday" {
		t.Errorf("card after move and note = %+v", c)
	}
	must(" \n", "note", "1")
	must("", "remove", "2")
	if cards := boardOf(t, dir); len(cards) != 1 || cards[0].ID != 1 || cards[0].Column != job.ColumnOffer || cards[0].Note != "" {
		t.Errorf("board after clearing the note of #1 and removing #2 = %+v", cards)
	}
}

func TestApplicationsRefusals(t *testing.T) {
	dir := project(t)
	store, err := db.Open(t.Context(), filepath.Join(dir, "data", "jobs.db"))
	if err != nil {
		t.Fatal(err)
	}
	found := &job.Job{Posting: job.Posting{Source: "himalayas", ExternalID: "gamma", Company: "Gamma", Title: "iOS Engineer"},
		Status: job.StatusSkippedDomain}
	if err := store.InsertJob(t.Context(), found); err != nil {
		t.Fatal(err)
	}
	if err := store.MarkApplied(t.Context(), found.ID, markedByHand); err != nil {
		t.Fatal(err)
	}
	store.Close()
	before := boardOf(t, dir)
	acme := func(flags ...string) []string {
		return append([]string{"add", "--company", "Acme", "--title", "iOS Engineer"}, flags...)
	}
	tooLong := strings.Repeat("é", 4001)
	for _, c := range []struct {
		args        []string
		stdin, want string
	}{
		{[]string{"add", "--title", "iOS Engineer"}, "", "--company"},
		{[]string{"add", "--title", "iOS Engineer", "--company", " "}, "", "--company"},
		{[]string{"add", "--title", "iOS Engineer", "--company", "!?"}, "", "--company"},
		{[]string{"add", "--company", "Acme"}, "", "--title"},
		{[]string{"add", "--company", "Acme", "--title", " "}, "", "--title"},
		{acme("--link", "jobs.example.com/acme"), "", "http"},
		{acme("--link", "ftp://jobs.example.com/acme"), "", "http"},
		{acme("--link", "https://"), "", "http"},
		{acme("--date", time.Now().AddDate(0, 0, 2).Format(time.DateOnly)), "", "future"},
		{acme("--date", "13/12/2026"), "", "YYYY-MM-DD"},
		{acme("--date", "2026-02-30"), "", "YYYY-MM-DD"},
		{acme("--column", "entrevista"), "", "not a column"},
		{acme("--channel", "fax"), "", "not a channel"},
		{acme("--confirmed", "13/12/2026"), "", "YYYY-MM-DD"},
		{acme("--confirmed", time.Now().AddDate(0, 0, 2).Format(time.DateOnly)), "", "future"},
		{acme("--date", "2026-01-05", "--confirmed", "2026-01-04"), "", "before"},
		{acme(), tooLong, "limit is 4000"},
		{[]string{"note", "1"}, tooLong, "limit is 4000"},
		{[]string{"note", "x"}, "x", "not an application id"},
		{[]string{"note", "99"}, "x", "not on the board"},
		{[]string{"move", "1", "SUBMITTED"}, "", "not a column"},
		{[]string{"move", "99", "offer"}, "", "not on the board"},
		{[]string{"move", "x", "offer"}, "", "not an application id"},
		{[]string{"move", "0", "offer"}, "", "not an application id"},
		{[]string{"remove", "1"}, "", "move this one to closed instead"},
		{[]string{"remove", "99"}, "", "not on the board"},
		{[]string{"archive", "1"}, "", "unknown command"},
	} {
		out, err := applications(t, dir, strings.NewReader(c.stdin), c.args...)
		if err == nil || !strings.Contains(err.Error(), c.want) || out != "" {
			t.Errorf("applications %.80q = %q, %v; want an error about %q", c.args, out, err, c.want)
		}
	}
	if after := boardOf(t, dir); !slices.Equal(after, before) {
		t.Errorf("refused commands changed the board: %+v, want %+v", after, before)
	}
	if _, err := applications(t, dir, strings.NewReader(strings.TrimSuffix(tooLong, "é")), "note", "1"); err != nil {
		t.Errorf("a note of 4000 characters: %v", err)
	}
}

func TestAddTellsHowAnEarlierKalicoSentTheApplication(t *testing.T) {
	dir := project(t)
	day := func(ago int) string { return time.Now().AddDate(0, 0, -ago).Format(time.DateOnly) }
	for _, flags := range [][]string{
		{"--company", "Acme", "--date", day(5), "--channel", "greenhouse", "--confirmed", day(4)},
		{"--company", "Beta", "--date", day(6), "--channel", "email"},
		{"--company", "Gamma", "--date", day(7), "--channel", "lever", "--confirmed", day(7), "--column", "closed"},
		{"--company", "Delta", "--channel", "ashby", "--confirmed", day(0)},
	} {
		if _, err := applications(t, dir, strings.NewReader(""), append([]string{"add", "--title", "iOS Engineer"}, flags...)...); err != nil {
			t.Fatalf("applications add %s: %v", strings.Join(flags, " "), err)
		}
	}
	var got []string
	for _, c := range boardOf(t, dir)[1:] {
		confirmed := "-"
		if !c.ConfirmedAt.IsZero() {
			confirmed = c.ConfirmedAt.Format(time.DateOnly)
		}
		got = append(got, strings.Join([]string{c.Company, c.Channel, string(c.Column), confirmed}, " "))
	}
	want := []string{"Acme greenhouse confirmed " + day(4), "Beta email sent -", "Gamma lever closed " + day(7)}
	if !slices.Equal(got, want) {
		t.Errorf("board = %q, want %q", got, want)
	}
}

func TestAddTakesTheNoteFromAPipeAndNeverWaitsForATerminal(t *testing.T) {
	dir := project(t)
	piped, write, err := os.Pipe()
	if err != nil {
		t.Fatal(err)
	}
	defer piped.Close()
	io.WriteString(write, "Sent through Ana\n")
	write.Close()
	terminal, err := os.Open("/dev/ptmx")
	if err != nil {
		t.Skip(err)
	}
	defer terminal.Close()
	for _, c := range []struct {
		company string
		stdin   io.Reader
		note    string
	}{{"Acme", piped, "Sent through Ana"}, {"Beta", terminal, ""}} {
		if _, err := applications(t, dir, c.stdin, "add", "--company", c.company, "--title", "iOS Engineer"); err != nil {
			t.Fatal(err)
		}
		if card := boardOf(t, dir)[0]; card.Company != c.company || card.Note != c.note {
			t.Errorf("card = %+v, want %s with the note %q", card, c.company, c.note)
		}
	}
}

func TestAddCountsDaysInTheTimezoneOfTheRules(t *testing.T) {
	saoPaulo, err := time.LoadLocation("America/Sao_Paulo")
	if err != nil {
		t.Fatal(err)
	}
	now := mustTime(t, "2026-12-14T01:30:00Z").In(saoPaulo)
	for date, want := range map[string]string{
		"":           "2026-12-13T22:30:00-03:00",
		"2026-12-13": "2026-12-13T22:30:00-03:00",
		"2026-12-12": "2026-12-12T00:00:00-03:00",
	} {
		a, err := addFlags{company: "Acme", title: "iOS Engineer", date: date}.parse(now)
		if got := a.AppliedAt.Format(time.RFC3339); err != nil || got != want {
			t.Errorf("--date %q = %s, %v; want %s", date, got, err, want)
		}
	}
	if a, err := (addFlags{company: "Acme", title: "iOS Engineer", date: "2026-12-14"}).parse(now); err == nil {
		t.Errorf("--date 2026-12-14 = %v; it is still the 13th in São Paulo", a.AppliedAt)
	}
}
