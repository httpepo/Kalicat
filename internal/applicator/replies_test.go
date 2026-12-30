package applicator

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/httpepo/kalico/internal/db"
	"github.com/httpepo/kalico/internal/job"
	"github.com/httpepo/kalico/internal/llm"
	"github.com/httpepo/kalico/internal/mail"
)

type fakeInbox struct {
	msgs []mail.Message
	err  error
}

func (f *fakeInbox) OldestSince(_ context.Context, since time.Time, limit int) ([]mail.Message, error) {
	if f.err != nil {
		return nil, f.err
	}
	received := slices.DeleteFunc(slices.Clone(f.msgs), func(m mail.Message) bool { return m.Date.Before(since) })
	slices.SortStableFunc(received, func(a, b mail.Message) int { return a.Date.Compare(b.Date) })
	return received[:min(limit, len(received))], nil
}

type fakeJudge struct {
	answers  map[string]string
	broken   map[string]error
	asked    []string
	requests []llm.ChatRequest
}

func (f *fakeJudge) Chat(_ context.Context, r llm.ChatRequest) (string, error) {
	_, rest, _ := strings.Cut(r.Prompt, "Subject: ")
	subject, _, _ := strings.Cut(rest, "\n")
	f.asked = append(f.asked, subject)
	f.requests = append(f.requests, r)
	if err := f.broken[subject]; err != nil {
		return "", err
	}
	return orDefault(f.answers[subject], "OTHER"), nil
}

type replyFixture struct {
	*testing.T
	store  *db.Store
	now    time.Time
	inbox  *fakeInbox
	model  *fakeJudge
	alerts []string
	reader *ReplyReader
}

func newReplyFixture(t *testing.T, answers map[string]string) *replyFixture {
	t.Helper()
	fx := &replyFixture{T: t, store: openStore(t), now: time.Date(2026, 12, 13, 18, 0, 0, 0, time.UTC), inbox: &fakeInbox{},
		model: &fakeJudge{answers: answers, broken: map[string]error{}}}
	fx.store.Now = func() time.Time { return fx.now }
	fx.reader = &ReplyReader{Store: fx.store, Inbox: fx.inbox, LLM: fx.model,
		Notify: func(_ context.Context, _, subject, _ string) { fx.alerts = append(fx.alerts, subject) }}
	return fx
}

func (fx *replyFixture) applied(ago time.Duration, company, title string, outcome job.Status) int64 {
	fx.Helper()
	ctx, now := fx.Context(), fx.now
	defer func() { fx.now = now }()
	fx.now = now.Add(-ago)
	j := &job.Job{Posting: job.Posting{Source: "test", ExternalID: company + title, Company: company, Title: title}, Status: job.StatusQueued}
	if err := fx.store.InsertJob(ctx, j); err != nil {
		fx.Fatal(err)
	}
	id, err := fx.store.StartApplication(ctx, j.ID, job.ATSLever, j.CompanyKey)
	if err == nil {
		err = fx.store.FinishApplication(ctx, id, j.ID, outcome, "outcome")
	}
	if err != nil {
		fx.Fatal(err)
	}
	return id
}

func (fx *replyFixture) receives(ago time.Duration, from, subject, text string) {
	fx.inbox.msgs = append(fx.inbox.msgs, mail.Message{ID: fmt.Sprintf("m%d", len(fx.inbox.msgs)), From: from, Subject: subject,
		Text: text, Date: fx.now.Add(-ago)})
}

func (fx *replyFixture) check() {
	fx.Helper()
	if err := fx.reader.Check(fx.Context()); err != nil {
		fx.Fatalf("Check = %v", err)
	}
}

func (fx *replyFixture) board() map[int64]db.Card {
	fx.Helper()
	cards, err := fx.store.Cards(fx.Context())
	if err != nil {
		fx.Fatal(err)
	}
	byID := map[int64]db.Card{}
	for _, c := range cards {
		byID[c.ID] = c
	}
	return byID
}

func (fx *replyFixture) wantAsked(want ...string) {
	fx.Helper()
	if !slices.Equal(fx.model.asked, want) {
		fx.Errorf("the model judged %q, want %q", fx.model.asked, want)
	}
}

func TestAnswersOfCompaniesMoveTheirCardsAndAlertOnce(t *testing.T) {
	fx := newReplyFixture(t, map[string]string{"Interview?": "INTERVIEW", "Offer letter": "OFFER", "Your application": "REJECTION"})
	acme := fx.applied(72*time.Hour, "Acme", "iOS Engineer", job.StatusSubmitted)
	beta := fx.applied(71*time.Hour, "Beta Labs", "Swift Engineer", job.StatusConfirmed)
	gamma := fx.applied(70*time.Hour, "Gamma, Inc.", "Mobile Engineer", job.StatusSubmitted)
	delta := fx.applied(69*time.Hour, "Delta", "iOS Lead", job.StatusConfirmed)
	fx.receives(5*time.Hour, "Marta <marta@acme.test>", "Interview?", "Hi Ana, can we talk on Thursday?")
	fx.receives(4*time.Hour, "People <people@hr.test>", "Offer letter", "Welcome to Beta Labs!")
	fx.receives(3*time.Hour, "Gamma <no-reply@ats.test>", "Your application", "We went with someone else.")
	fx.receives(2*time.Hour, "Delta <no-reply@ats.test>", "We got it", "Thank you for applying to Delta.")
	fx.receives(time.Hour, "Me <engine@kalico.test>", mail.AlertPrefix+" Applied to Acme — iOS Engineer", "Interview at Acme")
	for range 2 {
		fx.check()
		fx.now = fx.now.Add(time.Minute)
	}

	fx.wantAsked("Interview?", "Offer letter", "Your application", "We got it")
	for id, want := range map[int64]job.Column{acme: job.ColumnInterview, beta: job.ColumnOffer, gamma: job.ColumnClosed, delta: job.ColumnConfirmed} {
		if got := fx.board()[id]; got.Column != want {
			t.Errorf("%s is in %s, want %s", got.Company, got.Column, want)
		}
	}
	reply := fx.board()[acme].Reply
	received := time.Date(2026, 12, 13, 13, 0, 0, 0, time.UTC)
	if reply.Kind != job.ReplyInterview || reply.Subject != "Interview?" || reply.Sender != "Marta <marta@acme.test>" || !reply.ReceivedAt.Equal(received) {
		t.Errorf("reply of Acme = %+v", reply)
	}
	alerts := []string{"Acme wants to talk to you — iOS Engineer", "Beta Labs made you an offer — Swift Engineer",
		"Gamma, Inc. turned you down — Mobile Engineer"}
	if !slices.Equal(fx.alerts, alerts) {
		t.Errorf("alerts = %q, want %q", fx.alerts, alerts)
	}
}

func TestTheModelGetsOneMessageAtATimeAsPlainText(t *testing.T) {
	fx := newReplyFixture(t, nil)
	fx.applied(72*time.Hour, "Acme", "iOS Engineer", job.StatusSubmitted)
	fx.applied(71*time.Hour, "Beta", "Swift Engineer", job.StatusSubmitted)
	fx.receives(3*time.Hour, "Marta <marta@acme.test>", "First", strings.Repeat("é", 3999)+"!CUT")
	fx.receives(2*time.Hour, "Beta <jobs@beta.test>", "Second", "Short text")
	fx.check()
	if len(fx.model.requests) != 2 {
		t.Fatalf("%d requests, want one per message", len(fx.model.requests))
	}
	first := fx.model.requests[0]
	for _, want := range []string{"Acme", "iOS Engineer", "Marta <marta@acme.test>", "First", strings.Repeat("é", 3999) + "!"} {
		if !strings.Contains(first.Prompt, want) {
			t.Errorf("the request lacks %.40q", want)
		}
	}
	for _, never := range []string{"CUT", "Beta", "Second", "Short text"} {
		if strings.Contains(first.Prompt, never) {
			t.Errorf("the request about the first message contains %q", never)
		}
	}
	if len(first.Schema) > 0 || first.Temperature != 0 {
		t.Errorf("the request asks for a schema %q at temperature %v, want plain text at 0", first.Schema, first.Temperature)
	}
}

func TestHugeHeadersDoNotReachTheModelOrTheBoard(t *testing.T) {
	huge := strings.Repeat("x", 100_000)
	fx := newReplyFixture(t, nil)
	id := fx.applied(72*time.Hour, "Acme", "iOS Engineer", job.StatusSubmitted)
	fx.model.answers = map[string]string{"Acme " + huge[:495] + "…": "INTERVIEW"}
	fx.receives(3*time.Hour, huge+" <jobs@acme.test>", "Acme "+huge, "Hi")
	fx.check()
	for _, r := range fx.model.requests {
		if len(r.Prompt) > 4000 {
			t.Errorf("the request has %d bytes", len(r.Prompt))
		}
	}
	if got := fx.board()[id]; got.Column != job.ColumnInterview || len(got.Reply.Subject)+len(got.Reply.Sender) > 1100 {
		t.Errorf("card in %s with %d bytes of subject and %d of sender", got.Column, len(got.Reply.Subject), len(got.Reply.Sender))
	}
}

func TestAnAnswerThatIsNotOneOfTheWordsIsOther(t *testing.T) {
	for _, answer := range []string{"interview", "INTERVIEW.", "**INTERVIEW**", "INTERVIEW or OFFER", "The answer is OFFER", "REJECTED", "{}"} {
		fx := newReplyFixture(t, map[string]string{"Hello": answer})
		id := fx.applied(72*time.Hour, "Acme", "iOS Engineer", job.StatusSubmitted)
		fx.receives(2*time.Hour, "Acme <jobs@acme.test>", "Hello", "Hi")
		fx.check()
		fx.check()
		fx.wantAsked("Hello")
		if got := fx.board()[id]; got.Column != job.ColumnSent || len(fx.alerts) != 0 {
			t.Errorf("answer %q put the card in %s and sent %q", answer, got.Column, fx.alerts)
		}
	}
}

func TestAMessageBelongsToTheApplicationItAnswers(t *testing.T) {
	const day = 24 * time.Hour
	type application struct {
		ago     time.Duration
		company string
		title   string
		outcome job.Status
	}
	submitted := func(days int, company, title string) application {
		return application{time.Duration(days) * day, company, title, job.StatusSubmitted}
	}
	for _, c := range []struct {
		name         string
		applications []application
		from, text   string
		want         string
	}{
		{"the latest of two to one company", []application{submitted(150, "Acme", "Old"), submitted(3, "Acme", "New")},
			"Acme <jobs@acme.test>", "Hi", "New"},
		{"the one sent before the message", []application{submitted(150, "Acme", "Old"), {time.Hour, "Acme", "New", job.StatusSubmitted}},
			"Acme <jobs@acme.test>", "Hi", "Old"},
		{"one confirmed", []application{{3 * day, "Acme", "Confirmed", job.StatusConfirmed}}, "Acme <jobs@acme.test>", "Hi", "Confirmed"},
		{"none older than 180 days", []application{submitted(181, "Acme", "Old")}, "Acme <jobs@acme.test>", "Hi", ""},
		{"none that failed", []application{{3 * day, "Acme", "Failed", job.StatusFailed}}, "Acme <jobs@acme.test>", "Hi", ""},
		{"none for a company named only inside other words", []application{submitted(3, "Ramp", "iOS")},
			"Trampoline Park <info@trampoline.test>", "We are ramping up our rampart tours", ""},
		{"a common word when it stands alone", []application{submitted(3, "Ramp", "iOS")}, "Dana <dana@people.test>", "Greetings from Ramp!", "iOS"},
		{"a company without its suffix or accents", []application{submitted(3, "Itaúna Serviços Ltda.", "iOS")},
			"RH <rh@vagas.test>", "A Itauna Servicos agradece", "iOS"},
		{"the sender before a word of the text", []application{submitted(9, "Acme", "Right"), submitted(3, "Future", "Wrong")},
			"Acme <jobs@acme.test>", "We keep your resume for future openings", "Right"},
		{"the longest name among those that start together", []application{submitted(9, "Orchard Labs", "Right"), submitted(3, "Orchard", "Wrong")},
			"Orchard Labs <jobs@hire.test>", "Hi", "Right"},
		{"an address without the spaces of the name", []application{submitted(3, "Orchard Labs", "iOS")}, "Marta <marta@orchardlabs.test>", "Hi Ana", "iOS"},
	} {
		t.Run(c.name, func(t *testing.T) {
			fx := newReplyFixture(t, map[string]string{"Hello": "INTERVIEW"})
			for _, a := range c.applications {
				fx.applied(a.ago, a.company, a.title, a.outcome)
			}
			fx.receives(2*time.Hour, c.from, "Hello", c.text)
			fx.check()
			got := ""
			for _, card := range fx.board() {
				if card.Reply.Kind != "" {
					got += card.Title
				}
			}
			if got != c.want || (c.want == "") != (len(fx.model.asked) == 0) {
				t.Errorf("the reply went to %q after %d questions, want %q", got, len(fx.model.asked), c.want)
			}
		})
	}
}

func TestAnApplicationMadeByHandGetsItsReply(t *testing.T) {
	fx := newReplyFixture(t, map[string]string{"Hello": "OFFER"})
	id, err := fx.store.AddCard(t.Context(), db.AppliedByHand{Company: "Acme", Title: "iOS Engineer", AppliedAt: fx.now.Add(-48 * time.Hour)})
	if err != nil {
		t.Fatal(err)
	}
	fx.receives(2*time.Hour, "Acme <jobs@acme.test>", "Hello", "Hi")
	fx.check()
	if got := fx.board()[id]; got.Column != job.ColumnOffer {
		t.Errorf("card = %+v, want it in offer", got)
	}
	if err := fx.store.RemoveCard(t.Context(), id); err != nil {
		t.Errorf("removing it with its reply: %v", err)
	}
}

func TestEachCheckStartsAnHourBeforeTheLastOne(t *testing.T) {
	fx := newReplyFixture(t, nil)
	fx.applied(90*24*time.Hour, "Acme", "iOS Engineer", job.StatusSubmitted)
	from := "Acme <jobs@acme.test>"
	fx.receives(31*24*time.Hour, from, "31 days old", "")
	fx.receives(29*24*time.Hour, from, "29 days old", "")
	fx.check()
	fx.wantAsked("29 days old")

	fx.receives(61*time.Minute, from, "came late, 61 minutes before the check", "")
	fx.receives(59*time.Minute, from, "came late, 59 minutes before the check", "")
	fx.now = fx.now.Add(time.Hour)
	fx.receives(time.Minute, from, "new", "")
	fx.check()
	fx.wantAsked("29 days old", "came late, 59 minutes before the check", "new")

	fx.now = fx.now.Add(45 * 24 * time.Hour)
	fx.receives(31*24*time.Hour, from, "while the Mac was off, too old", "")
	fx.receives(29*24*time.Hour, from, "while the Mac was off", "")
	fx.check()
	fx.wantAsked("29 days old", "came late, 59 minutes before the check", "new", "while the Mac was off")
}

func TestAFullMailboxIsReadInPartsWithoutLosingAMessage(t *testing.T) {
	fx := newReplyFixture(t, nil)
	fx.applied(90*24*time.Hour, "Acme", "iOS Engineer", job.StatusSubmitted)
	var all []string
	for i := range 450 {
		subject := fmt.Sprintf("message %d", i)
		fx.receives(time.Duration(5000-i)*time.Minute, "Acme <jobs@acme.test>", subject, "")
		all = append(all, subject)
	}
	for _, seen := range []int{200, 399, 450, 450} {
		fx.check()
		fx.wantAsked(all[:seen]...)
		fx.now = fx.now.Add(time.Minute)
	}
}

func TestAModelThatFailsHalfwayLeavesTheRestForTheNextCheck(t *testing.T) {
	fx := newReplyFixture(t, map[string]string{"First": "INTERVIEW", "Second": "REJECTION", "Third": "OFFER"})
	acme := fx.applied(72*time.Hour, "Acme", "iOS Engineer", job.StatusSubmitted)
	beta := fx.applied(71*time.Hour, "Beta", "iOS Engineer", job.StatusSubmitted)
	gamma := fx.applied(70*time.Hour, "Gamma", "iOS Engineer", job.StatusSubmitted)
	fx.receives(30*time.Hour, "Acme <jobs@acme.test>", "First", "")
	fx.receives(29*time.Hour, "Beta <jobs@beta.test>", "Second", "")
	fx.receives(28*time.Hour, "Gamma <jobs@gamma.test>", "Third", "")
	outOfMemory := &llm.APIError{Status: 507, Message: "not enough memory"}
	fx.model.broken["Second"] = outOfMemory
	for range 2 {
		if err := fx.reader.Check(t.Context()); !errors.Is(err, outOfMemory) {
			t.Fatalf("Check = %v, want the failure of the model", err)
		}
		fx.now = fx.now.Add(time.Hour)
	}
	fx.wantAsked("First", "Second", "Second")
	board := fx.board()
	if board[acme].Column != job.ColumnInterview || board[beta].Column != job.ColumnSent || board[gamma].Column != job.ColumnSent {
		t.Errorf("board = %s, %s, %s; want only the first moved", board[acme].Column, board[beta].Column, board[gamma].Column)
	}
	delete(fx.model.broken, "Second")
	fx.check()
	fx.wantAsked("First", "Second", "Second", "Second", "Third")
	board = fx.board()
	if board[acme].Column != job.ColumnInterview || board[beta].Column != job.ColumnClosed || board[gamma].Column != job.ColumnOffer {
		t.Errorf("board = %s, %s, %s; want interview, closed, offer", board[acme].Column, board[beta].Column, board[gamma].Column)
	}
	if len(fx.alerts) != 3 {
		t.Errorf("alerts = %q, want one per reply", fx.alerts)
	}
}

func TestAnEndlessAnswerDoesNotHoldTheOtherReplies(t *testing.T) {
	fx := newReplyFixture(t, map[string]string{"Hello": "INTERVIEW"})
	id := fx.applied(72*time.Hour, "Acme", "iOS Engineer", job.StatusSubmitted)
	fx.receives(3*time.Hour, "Acme Fans <fans@news.test>", "Never stop writing about Acme", "")
	fx.receives(2*time.Hour, "Acme <jobs@acme.test>", "Hello", "")
	fx.model.broken["Never stop writing about Acme"] = llm.ErrCutAnswer
	fx.check()
	fx.check()
	fx.wantAsked("Never stop writing about Acme", "Hello")
	if got := fx.board()[id]; got.Column != job.ColumnInterview {
		t.Errorf("card = %+v, want it in interview", got)
	}
	for _, r := range fx.model.requests {
		if r.MaxTokens < 5 || r.MaxTokens > 20 {
			t.Errorf("an answer may take %d tokens, want room for one word and no more", r.MaxTokens)
		}
	}
}

func TestAStopDoesNotCutTheAlertOfASavedReply(t *testing.T) {
	fx := newReplyFixture(t, map[string]string{"First": "INTERVIEW", "Second": "OFFER"})
	fx.applied(72*time.Hour, "Acme", "iOS Engineer", job.StatusSubmitted)
	fx.receives(3*time.Hour, "Acme <jobs@acme.test>", "First", "")
	fx.receives(2*time.Hour, "Acme <jobs@acme.test>", "Second", "")
	ctx, stop := context.WithCancel(t.Context())
	defer stop()
	alerts := 0
	fx.reader.Notify = func(ctx context.Context, _, _, _ string) {
		stop()
		if ctx.Err() == nil {
			alerts++
		}
	}
	if err := fx.reader.Check(ctx); !errors.Is(err, context.Canceled) {
		t.Errorf("Check = %v, want it to stop", err)
	}
	if alerts != 1 {
		t.Errorf("%d alerts could still be sent after the stop, want the one of the saved reply", alerts)
	}
}

func TestAMailboxThatFailsIsReadAgainFromTheSamePoint(t *testing.T) {
	fx := newReplyFixture(t, nil)
	fx.applied(72*time.Hour, "Acme", "iOS Engineer", job.StatusSubmitted)
	fx.check()
	fx.receives(0, "Acme <jobs@acme.test>", "Hello", "")
	fx.inbox.err = errors.New("imap: connection refused")
	for range 3 {
		fx.now = fx.now.Add(time.Hour)
		if err := fx.reader.Check(t.Context()); !errors.Is(err, fx.inbox.err) {
			t.Fatalf("Check = %v, want %v", err, fx.inbox.err)
		}
	}
	fx.inbox.err = nil
	fx.check()
	fx.wantAsked("Hello")
}
