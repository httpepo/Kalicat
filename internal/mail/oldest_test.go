package mail

import (
	"fmt"
	"net"
	"slices"
	"strconv"
	"testing"
	"time"

	"github.com/emersion/go-imap/v2"
	"github.com/emersion/go-imap/v2/imapclient"
)

func inboxAt(t *testing.T, addr string) *Client {
	t.Helper()
	host, port, err := net.SplitHostPort(addr)
	if err != nil {
		t.Fatal(err)
	}
	p, err := strconv.Atoi(port)
	if err != nil {
		t.Fatal(err)
	}
	return &Client{Cfg: Config{Username: "engine@test.dev", Password: "secret", IMAPHost: host, IMAPPort: p, Insecure: true}}
}

func subjects(msgs []Message) []string {
	var out []string
	for _, m := range msgs {
		out = append(out, m.Subject)
	}
	return out
}

func TestOldestSinceLeavesTheNewestForTheNextRead(t *testing.T) {
	addr := startIMAP(t)
	noon := time.Date(2026, 12, 13, 12, 0, 0, 0, time.UTC)
	for i, minutes := range []int{50, -1, 0, 20, 10, 30, 60, -600} {
		appendMailAt(t, addr, noon.Add(time.Duration(minutes)*time.Minute),
			fmt.Sprintf("From: Acme <jobs@acme.test>\nSubject: at %d\nMessage-ID: <m%d@acme.test>\n\nHello %d\n", minutes, i, minutes))
	}
	c := inboxAt(t, addr)
	first, err := c.OldestSince(t.Context(), noon, 3)
	if err != nil {
		t.Fatal(err)
	}
	if got, want := subjects(first), []string{"at 0", "at 10", "at 20"}; !slices.Equal(got, want) {
		t.Fatalf("first read = %q, want %q", got, want)
	}
	if m := first[1]; m.ID != "m4@acme.test" || m.From != "Acme <jobs@acme.test>" || m.Text != "Hello 10" || !m.Date.Equal(noon.Add(10*time.Minute)) {
		t.Errorf("message = %+v", m)
	}
	rest, err := c.OldestSince(t.Context(), first[2].Date, 200)
	if err != nil {
		t.Fatal(err)
	}
	if got, want := subjects(rest), []string{"at 20", "at 30", "at 50", "at 60"}; !slices.Equal(got, want) {
		t.Errorf("second read = %q, want %q", got, want)
	}
	if none, err := c.OldestSince(t.Context(), noon.Add(2*time.Hour), 200); err != nil || len(none) != 0 {
		t.Errorf("after the last message = %q, %v", subjects(none), err)
	}
}

func TestEveryMessageHasAnIDOfItsOwn(t *testing.T) {
	addr := startIMAP(t)
	noon := time.Date(2026, 12, 13, 12, 0, 0, 0, time.UTC)
	for _, m := range []struct {
		at      time.Time
		headers string
	}{
		{noon, "From: Acme <jobs@acme.test>\nSubject: Interview"},
		{noon, "From: Acme <jobs@acme.test>\nSubject: Offer"},
		{noon, "From: Beta <jobs@beta.test>\nSubject: Interview"},
		{noon.Add(time.Second), "From: Acme <jobs@acme.test>\nSubject: Interview"},
		{noon.Add(time.Minute), "From: Acme <jobs@acme.test>\nSubject: Interview\nMessage-ID: <real@acme.test>"},
	} {
		appendMailAt(t, addr, m.at, m.headers+"\n\nHello\n")
	}
	c := inboxAt(t, addr)
	ids := func() []string {
		t.Helper()
		msgs, err := c.OldestSince(t.Context(), noon, 200)
		if err != nil {
			t.Fatal(err)
		}
		var out []string
		for _, m := range msgs {
			out = append(out, m.ID)
		}
		return out
	}
	first := ids()
	if len(first) != 5 || first[4] != "real@acme.test" {
		t.Fatalf("ids = %q", first)
	}
	if distinct := slices.Compact(slices.Sorted(slices.Values(first))); len(distinct) != 5 || distinct[0] == "" {
		t.Errorf("ids = %q, want five different ones", first)
	}
	if again := ids(); !slices.Equal(again, first) {
		t.Errorf("the ids changed between two reads: %q, then %q", first, again)
	}
}

func TestReadingLeavesMessagesUnread(t *testing.T) {
	addr := startIMAP(t)
	received := time.Now().Add(-time.Hour)
	appendMailAt(t, addr, received, "From: Acme <jobs@acme.test>\nSubject: Interview\n\nCan we talk on Thursday?\n")
	msgs, err := inboxAt(t, addr).OldestSince(t.Context(), received.Add(-time.Minute), 200)
	if err != nil || len(msgs) != 1 || msgs[0].Text != "Can we talk on Thursday?" {
		t.Fatalf("read %+v, %v", msgs, err)
	}
	cl, err := imapclient.DialInsecure(addr, nil)
	if err != nil {
		t.Fatal(err)
	}
	defer cl.Close()
	if err := cl.Login("engine@test.dev", "secret").Wait(); err != nil {
		t.Fatal(err)
	}
	if _, err := cl.Select("INBOX", nil).Wait(); err != nil {
		t.Fatal(err)
	}
	seen := func(options *imap.FetchOptions) bool {
		t.Helper()
		options.Flags = true
		got, err := cl.Fetch(imap.SeqSetNum(1), options).Collect()
		if err != nil || len(got) != 1 {
			t.Fatalf("fetched %d messages, %v", len(got), err)
		}
		return slices.Contains(got[0].Flags, imap.FlagSeen)
	}
	if seen(&imap.FetchOptions{}) {
		t.Error("the message is marked as read")
	}
	if !seen(&imap.FetchOptions{BodySection: []*imap.FetchItemBodySection{{}}}) {
		t.Error("this server never marks a message as read, so the check above proves nothing")
	}
}
