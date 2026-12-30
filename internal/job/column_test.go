package job

import "testing"

func TestColumnOfPutsTheUsersChoiceBeforeTheEnginesStatus(t *testing.T) {
	for _, c := range []struct {
		stage  Column
		status Status
		want   Column
	}{
		{"", StatusSubmitted, ColumnSent},
		{"", StatusConfirmed, ColumnConfirmed},
		{ColumnSent, StatusConfirmed, ColumnSent},
		{ColumnConfirmed, StatusSubmitted, ColumnConfirmed},
		{ColumnInterview, StatusSubmitted, ColumnInterview},
		{ColumnInterview, StatusConfirmed, ColumnInterview},
		{ColumnOffer, StatusConfirmed, ColumnOffer},
		{ColumnClosed, StatusSubmitted, ColumnClosed},
	} {
		if got := ColumnOf(c.stage, c.status); got != c.want {
			t.Errorf("ColumnOf(%q, %s) = %s, want %s", c.stage, c.status, got, c.want)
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
