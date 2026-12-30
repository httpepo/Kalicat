package job

import "fmt"

type Column string

const (
	ColumnSent      Column = "sent"
	ColumnConfirmed Column = "confirmed"
	ColumnInterview Column = "interview"
	ColumnOffer     Column = "offer"
	ColumnClosed    Column = "closed"
)

func ParseColumn(s string) (Column, error) {
	switch c := Column(s); c {
	case ColumnSent, ColumnConfirmed, ColumnInterview, ColumnOffer, ColumnClosed:
		return c, nil
	}
	return "", fmt.Errorf("%q is not a column: use sent, confirmed, interview, offer or closed", s)
}

func ColumnOf(stage Column, latest ReplyKind, status Status) Column {
	switch {
	case stage != "":
		return stage
	case latest == ReplyInterview:
		return ColumnInterview
	case latest == ReplyOffer:
		return ColumnOffer
	case latest == ReplyRejection:
		return ColumnClosed
	case status == StatusConfirmed:
		return ColumnConfirmed
	}
	return ColumnSent
}
