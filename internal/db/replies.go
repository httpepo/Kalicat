package db

import (
	"context"
	"time"

	"github.com/httpepo/kalico/internal/job"
)

type Reply struct {
	MessageID     string        `json:"-"`
	ApplicationID int64         `json:"-"`
	Kind          job.ReplyKind `json:"kind"`
	Subject       string        `json:"subject"`
	Sender        string        `json:"sender"`
	ReceivedAt    time.Time     `json:"received_at"`
}

func (r Reply) IsZero() bool { return r.Kind == "" }

const latestReply = `(SELECT message_id FROM replies WHERE application_id = a.id AND kind != '` + string(job.ReplyOther) + `'
	ORDER BY received_at DESC, rowid DESC LIMIT 1)`

func (s *Store) HasReply(ctx context.Context, messageID string) (bool, error) {
	var n int
	err := s.db.QueryRowContext(ctx, `SELECT COUNT(*) FROM replies WHERE message_id = ?`, messageID).Scan(&n)
	return n > 0, err
}

func (s *Store) SaveReply(ctx context.Context, r Reply) (added bool, err error) {
	res, err := s.db.ExecContext(ctx, `INSERT INTO replies (message_id, application_id, kind, subject, sender, received_at)
		VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT(message_id) DO NOTHING`,
		r.MessageID, r.ApplicationID, string(r.Kind), r.Subject, r.Sender, r.ReceivedAt.Unix())
	if err != nil {
		return false, err
	}
	n, err := res.RowsAffected()
	return n > 0, err
}
