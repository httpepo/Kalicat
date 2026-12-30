package job

import "testing"

func TestColumnOfPutsTheUserThenTheReplyThenTheEngine(t *testing.T) {
	for _, c := range []struct {
		stage  Column
		latest ReplyKind
		status Status
		want   Column
	}{
		{"", "", StatusSubmitted, ColumnSent},
		{"", "", StatusConfirmed, ColumnConfirmed},
		{"", ReplyOther, StatusSubmitted, ColumnSent},
		{"", ReplyOther, StatusConfirmed, ColumnConfirmed},
		{"", ReplyInterview, StatusSubmitted, ColumnInterview},
		{"", ReplyInterview, StatusConfirmed, ColumnInterview},
		{"", ReplyOffer, StatusConfirmed, ColumnOffer},
		{"", ReplyRejection, StatusSubmitted, ColumnClosed},
		{"", ReplyRejection, StatusConfirmed, ColumnClosed},
		{ColumnSent, "", StatusConfirmed, ColumnSent},
		{ColumnSent, ReplyInterview, StatusConfirmed, ColumnSent},
		{ColumnConfirmed, "", StatusSubmitted, ColumnConfirmed},
		{ColumnInterview, "", StatusSubmitted, ColumnInterview},
		{ColumnInterview, ReplyRejection, StatusConfirmed, ColumnInterview},
		{ColumnOffer, "", StatusConfirmed, ColumnOffer},
		{ColumnClosed, "", StatusSubmitted, ColumnClosed},
		{ColumnClosed, ReplyOffer, StatusConfirmed, ColumnClosed},
	} {
		if got := ColumnOf(c.stage, c.latest, c.status); got != c.want {
			t.Errorf("ColumnOf(%q, %q, %s) = %s, want %s", c.stage, c.latest, c.status, got, c.want)
		}
	}
}

func TestParseColumnTakesOnlyTheFiveColumns(t *testing.T) {
	for _, name := range []string{"sent", "confirmed", "interview", "offer", "closed"} {
		if c, err := ParseColumn(name); err != nil || string(c) != name {
			t.Errorf("ParseColumn(%q) = %q, %v", name, c, err)
		}
	}
	for _, name := range []string{"", "Sent", "entrevista", "SUBMITTED"} {
		if c, err := ParseColumn(name); err == nil {
			t.Errorf("ParseColumn(%q) = %q, want an error", name, c)
		}
	}
}
