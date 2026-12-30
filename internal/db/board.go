package db

import (
	"cmp"
	"context"
	"crypto/rand"
	"database/sql"
	"errors"
	"slices"
	"time"

	"github.com/httpepo/kalico/internal/job"
)

type Card struct {
	ID          int64      `json:"id"`
	JobID       int64      `json:"job_id"`
	Company     string     `json:"company"`
	Title       string     `json:"title"`
	Location    string     `json:"location,omitempty"`
	Link        string     `json:"link,omitempty"`
	Channel     string     `json:"channel"`
	Column      job.Column `json:"column"`
	Expired     bool       `json:"expired"`
	Note        string     `json:"note,omitempty"`
	AppliedAt   time.Time  `json:"applied_at"`
	ConfirmedAt time.Time  `json:"confirmed_at,omitzero"`
	ResumePath  string     `json:"resume_path,omitempty"`
	AddedByHand bool       `json:"added_by_hand"`
	Reply       Reply      `json:"reply,omitzero"`
}

const (
	sourceManual = "manual"
	addedByHand  = "added by hand (job-engine applications add)"
	sentStatuses = `('` + string(job.StatusSubmitted) + `', '` + string(job.StatusConfirmed) + `')`
)

var (
	ErrNotOnBoard     = errors.New("not on the board, which holds the SUBMITTED and CONFIRMED applications")
	ErrNotAddedByHand = errors.New("only one added by hand can be removed: move this one to closed instead")
)

func (s *Store) Cards(ctx context.Context) ([]Card, error) {
	return s.cards(ctx, `ORDER BY a.started_at DESC, a.id DESC`)
}

func (s *Store) CardsWithGoodNewsSince(ctx context.Context, since time.Time) ([]Card, error) {
	return s.cards(ctx, `AND r.kind IN (?, ?) AND r.received_at >= ? ORDER BY r.received_at DESC, a.id DESC`,
		string(job.ReplyInterview), string(job.ReplyOffer), since.Unix())
}

func (s *Store) cards(ctx context.Context, filterAndOrder string, args ...any) ([]Card, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT a.id, a.job_id, j.company, j.title, j.location,
		CASE WHEN j.url = '' THEN j.apply_url ELSE j.url END, a.channel, a.stage, a.staged_at, a.status, a.note, a.started_at,
		a.confirmed_at, j.resume_path, j.source = ?,
		COALESCE(r.kind, ''), COALESCE(r.subject, ''), COALESCE(r.sender, ''), r.received_at
		FROM applications a JOIN jobs j ON j.id = a.job_id LEFT JOIN replies r ON r.message_id = `+latestReply+`
		WHERE a.status IN `+sentStatuses+` `+filterAndOrder, append([]any{sourceManual}, args...)...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	now := s.Now()
	cards := []Card{}
	for rows.Next() {
		var c Card
		var stage job.Column
		var status job.Status
		var applied int64
		var staged, confirmed, replied sql.NullInt64
		if err := rows.Scan(&c.ID, &c.JobID, &c.Company, &c.Title, &c.Location, &c.Link, &c.Channel, &stage, &staged, &status,
			&c.Note, &applied, &confirmed, &c.ResumePath, &c.AddedByHand,
			&c.Reply.Kind, &c.Reply.Subject, &c.Reply.Sender, &replied); err != nil {
			return nil, err
		}
		c.Column = job.ColumnOf(stage, c.Reply.Kind, status)
		c.AppliedAt, c.ConfirmedAt, c.Reply.ReceivedAt = time.Unix(applied, 0), fromUnix(confirmed), fromUnix(replied)
		if c.Column != job.ColumnClosed && now.After(c.expiresAt(fromUnix(staged))) {
			c.Column, c.Expired = job.ColumnClosed, c.Reply.Kind != job.ReplyRejection
		}
		cards = append(cards, c)
	}
	return cards, rows.Err()
}

func (c Card) expiresAt(movedAt time.Time) time.Time {
	news := []time.Time{c.AppliedAt, c.ConfirmedAt, movedAt}
	if c.Reply.Kind != job.ReplyRejection {
		news = append(news, c.Reply.ReceivedAt)
	}
	return slices.MaxFunc(news, time.Time.Compare).AddDate(0, 1, 0)
}

func (s *Store) MoveCard(ctx context.Context, id int64, to job.Column) error {
	return s.editCard(ctx, id, `stage = ?, staged_at = ?`, string(to), s.Now().Unix())
}

func (s *Store) SetCardNote(ctx context.Context, id int64, note string) error {
	return s.editCard(ctx, id, `note = ?`, note)
}

func (s *Store) editCard(ctx context.Context, id int64, set string, values ...any) error {
	res, err := s.db.ExecContext(ctx, `UPDATE applications SET `+set+` WHERE id = ? AND status IN `+sentStatuses, append(values, id)...)
	if err != nil {
		return err
	}
	changed, err := res.RowsAffected()
	if err == nil && changed == 0 {
		return ErrNotOnBoard
	}
	return err
}

type AppliedByHand struct {
	Company     string
	Title       string
	Link        string
	Note        string
	Channel     string
	Stage       job.Column
	AppliedAt   time.Time
	ConfirmedAt time.Time
}

func (s *Store) AddCard(ctx context.Context, a AppliedByHand) (int64, error) {
	var id int64
	status := job.StatusSubmitted
	if !a.ConfirmedAt.IsZero() {
		status = job.StatusConfirmed
	}
	var stagedAt time.Time
	if a.Stage != "" {
		stagedAt = s.Now()
	}
	err := s.tx(ctx, func(tx *sql.Tx) error {
		now, applied, key := s.Now().Unix(), a.AppliedAt.Unix(), job.CompanyKey(a.Company)
		res, err := tx.ExecContext(ctx, `INSERT INTO jobs (source, external_id, company, company_key, title, url,
			first_seen_at, last_seen_at, status, reason, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
			sourceManual, rand.Text(), a.Company, key, a.Title, a.Link, now, now, string(status), addedByHand, now)
		if err != nil {
			return err
		}
		jobID, err := res.LastInsertId()
		if err != nil {
			return err
		}
		res, err = tx.ExecContext(ctx, `INSERT INTO applications (job_id, channel, status, detail, company_key, started_at,
			finished_at, confirmed_at, stage, staged_at, note) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`, jobID,
			cmp.Or(a.Channel, job.ChannelManual), string(status), addedByHand, key, applied, applied, unix(a.ConfirmedAt),
			string(a.Stage), unix(stagedAt), a.Note)
		if err != nil {
			return err
		}
		id, err = res.LastInsertId()
		return err
	})
	return id, err
}

func (s *Store) RemoveCard(ctx context.Context, id int64) error {
	return s.tx(ctx, func(tx *sql.Tx) error {
		var jobID int64
		var byHand bool
		err := tx.QueryRowContext(ctx, `SELECT j.id, j.source = ? FROM applications a JOIN jobs j ON j.id = a.job_id
			WHERE a.id = ? AND a.status IN `+sentStatuses, sourceManual, id).Scan(&jobID, &byHand)
		switch {
		case errors.Is(err, sql.ErrNoRows):
			return ErrNotOnBoard
		case err != nil:
			return err
		case !byHand:
			return ErrNotAddedByHand
		}
		if _, err := tx.ExecContext(ctx, `DELETE FROM applications WHERE id = ?`, id); err != nil {
			return err
		}
		if err := s.unmerge(ctx, tx, jobID); err != nil {
			return err
		}
		_, err = tx.ExecContext(ctx, `DELETE FROM jobs WHERE id = ?`, jobID)
		return err
	})
}

func (s *Store) unmerge(ctx context.Context, tx *sql.Tx, canonicalID int64) error {
	const lastOutcome = ` FROM applications a WHERE a.job_id = jobs.id AND a.finished_at IS NOT NULL ORDER BY a.id DESC LIMIT 1`
	_, err := tx.ExecContext(ctx, `UPDATE jobs SET canonical_id = NULL, updated_at = ?,
		status = COALESCE((SELECT a.status`+lastOutcome+`), ?), reason = COALESCE((SELECT a.detail`+lastOutcome+`), '')
		WHERE canonical_id = ?`, s.Now().Unix(), string(job.StatusNew), canonicalID)
	return err
}
