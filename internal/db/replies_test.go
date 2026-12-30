package db

import (
	"context"
	"slices"
	"testing"
	"time"

	"github.com/httpepo/kalico/internal/job"
)

func saveReply(t *testing.T, s *Store, r Reply) {
	t.Helper()
	if added, err := s.SaveReply(context.Background(), r); err != nil || !added {
		t.Fatalf("SaveReply(%+v) = %v, %v; want it saved", r, added, err)
	}
}

func TestTheLatestReplyMovesTheCardUntilTheUserPlacesIt(t *testing.T) {
	ctx := context.Background()
	s, now := newStore(t)
	id, j := engineCard(t, s, "Acme", job.StatusSubmitted, "sent by e-mail")
	if err := s.ConfirmApplication(ctx, id, j.ID); err != nil {
		t.Fatal(err)
	}
	if got := cardsByID(t, s)[id]; got.Column != job.ColumnConfirmed || got.Reply != (Reply{}) {
		t.Fatalf("card before any reply = %+v", got)
	}
	for _, step := range []struct {
		message string
		kind    job.ReplyKind
		hours   int
		column  job.Column
		shown   string
	}{
		{"acknowledged", job.ReplyOther, 1, job.ColumnConfirmed, ""},
		{"invited", job.ReplyInterview, 2, job.ColumnInterview, "invited"},
		{"offered", job.ReplyOffer, 9, job.ColumnOffer, "offered"},
		{"found late", job.ReplyRejection, 3, job.ColumnOffer, "offered"},
		{"newsletter", job.ReplyOther, 10, job.ColumnOffer, "offered"},
		{"refused", job.ReplyRejection, 11, job.ColumnClosed, "refused"},
		{"same second", job.ReplyInterview, 11, job.ColumnInterview, "same second"},
	} {
		at := now.Add(time.Duration(step.hours) * time.Hour)
		saveReply(t, s, Reply{MessageID: step.message, ApplicationID: id, Kind: step.kind, Subject: step.message,
			Sender: "Marta <marta@acme.test>", ReceivedAt: at})
		got := cardsByID(t, s)[id]
		if got.Column != step.column || got.Reply.Subject != step.shown {
			t.Errorf("after %q the card is in %s showing %q, want %s showing %q", step.message, got.Column, got.Reply.Subject, step.column, step.shown)
		}
		if step.shown == step.message && (got.Reply.Kind != step.kind || got.Reply.Sender != "Marta <marta@acme.test>" || !got.Reply.ReceivedAt.Equal(at)) {
			t.Errorf("reply after %q = %+v", step.message, got.Reply)
		}
	}
	if err := s.MoveCard(ctx, id, job.ColumnSent); err != nil {
		t.Fatal(err)
	}
	if got := cardsByID(t, s)[id]; got.Column != job.ColumnSent || got.Reply.Subject != "same second" {
		t.Errorf("card placed by the user = %+v, want it in sent, still showing the reply", got)
	}
}

func TestAMessageIsAReplyOnlyOnce(t *testing.T) {
	ctx := context.Background()
	s, now := newStore(t)
	id, _ := engineCard(t, s, "Acme", job.StatusSubmitted, "sent by e-mail")
	if known, err := s.HasReply(ctx, "m1"); err != nil || known {
		t.Errorf("HasReply before saving = %v, %v", known, err)
	}
	saveReply(t, s, Reply{MessageID: "m1", ApplicationID: id, Kind: job.ReplyInterview, Subject: "Interview", ReceivedAt: *now})
	if known, err := s.HasReply(ctx, "m1"); err != nil || !known {
		t.Errorf("HasReply after saving = %v, %v", known, err)
	}
	again, err := s.SaveReply(ctx, Reply{MessageID: "m1", ApplicationID: id, Kind: job.ReplyRejection, Subject: "Interview", ReceivedAt: *now})
	if err != nil || again {
		t.Errorf("saving it again = %v, %v; want it refused without an error", again, err)
	}
	if got := cardsByID(t, s)[id]; got.Column != job.ColumnInterview {
		t.Errorf("the second save moved the card to %s", got.Column)
	}
}

func TestRemovingAnApplicationTakesItsRepliesAlong(t *testing.T) {
	ctx := context.Background()
	s, now := newStore(t)
	kept, _ := engineCard(t, s, "Acme", job.StatusSubmitted, "sent by e-mail")
	saveReply(t, s, Reply{MessageID: "acme", ApplicationID: kept, Kind: job.ReplyOffer, ReceivedAt: *now})
	before := dumpTable(t, s, "replies")
	byHand := handCard(t, s, AppliedByHand{Company: "Beta", Title: "iOS Engineer", AppliedAt: *now})
	saveReply(t, s, Reply{MessageID: "beta", ApplicationID: byHand, Kind: job.ReplyInterview, ReceivedAt: *now})
	saveReply(t, s, Reply{MessageID: "beta thanks", ApplicationID: byHand, Kind: job.ReplyOther, ReceivedAt: *now})
	if err := s.RemoveCard(ctx, byHand); err != nil {
		t.Fatalf("an application with replies was not removed: %v", err)
	}
	if after := dumpTable(t, s, "replies"); after != before {
		t.Errorf("replies after the removal:\nwant:\n%s\ngot:\n%s", before, after)
	}
	if _, ok := cardsByID(t, s)[byHand]; ok {
		t.Error("the card is still on the board")
	}
}

func TestGoodNewsIsTheLatestReplyOfEachApplication(t *testing.T) {
	ctx := context.Background()
	s, now := newStore(t)
	week := now.Add(-7 * 24 * time.Hour)
	for _, c := range []struct {
		company string
		replies []Reply
	}{
		{"Silent", nil},
		{"Invited", []Reply{{Kind: job.ReplyInterview, ReceivedAt: now.Add(-3 * time.Hour)}, {Kind: job.ReplyOther, ReceivedAt: now.Add(-time.Hour)}}},
		{"Invited Twice", []Reply{{Kind: job.ReplyInterview, ReceivedAt: now.Add(-50 * time.Hour)}, {Kind: job.ReplyInterview, ReceivedAt: now.Add(-2 * time.Hour)}}},
		{"Refused", []Reply{{Kind: job.ReplyRejection, ReceivedAt: now.Add(-time.Hour)}}},
		{"Invited Then Refused", []Reply{{Kind: job.ReplyInterview, ReceivedAt: now.Add(-40 * time.Hour)}, {Kind: job.ReplyRejection, ReceivedAt: now.Add(-time.Hour)}}},
		{"Offered A Week Ago", []Reply{{Kind: job.ReplyOffer, ReceivedAt: week}}},
		{"Offered Before", []Reply{{Kind: job.ReplyOffer, ReceivedAt: week.Add(-time.Second)}}},
	} {
		id, _ := engineCard(t, s, c.company, job.StatusSubmitted, "sent by e-mail")
		for _, r := range c.replies {
			r.ApplicationID, r.MessageID = id, c.company+r.ReceivedAt.String()
			saveReply(t, s, r)
		}
	}
	cards, err := s.CardsWithGoodNewsSince(ctx, week)
	if err != nil {
		t.Fatal(err)
	}
	var got []string
	for _, c := range cards {
		got = append(got, c.Company+" "+string(c.Reply.Kind)+" "+now.Sub(c.Reply.ReceivedAt).String())
	}
	want := []string{"Invited Twice interview 2h0m0s", "Invited interview 3h0m0s", "Offered A Week Ago offer 168h0m0s"}
	if !slices.Equal(got, want) {
		t.Errorf("good news = %q, want %q", got, want)
	}
}
