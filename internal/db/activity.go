package db

import (
	"context"
	"slices"
	"time"

	"github.com/httpepo/kalico/internal/job"
)

type ActivityKind string

const (
	ActivitySubmitted ActivityKind = "submitted"
	ActivityConfirmed ActivityKind = "confirmed"
	ActivityFailed    ActivityKind = "failed"
	ActivityReview    ActivityKind = "review"
	ActivityReply     ActivityKind = "reply"
	ActivityNewJobs   ActivityKind = "new_jobs"
)

type Activity struct {
	At      time.Time
	Kind    ActivityKind
	JobID   int64
	Company string
	Title   string
	Detail  string
	Count   int
	Sources []string
}

func (s *Store) RecentActivity(ctx context.Context, limit int) ([]Activity, error) {
	var out []Activity
	for _, read := range []func(context.Context, int) ([]Activity, error){s.applicationActivity, s.reviewActivity, s.replyActivity,
		s.collectionActivity} {
		latest, err := read(ctx, limit)
		if err != nil {
			return nil, err
		}
		out = append(out, latest...)
	}
	slices.SortStableFunc(out, func(a, b Activity) int { return b.At.Compare(a.At) })
	return out[:min(limit, len(out))], nil
}

func (s *Store) applicationActivity(ctx context.Context, limit int) ([]Activity, error) {
	apps, err := s.applications(ctx, `WHERE a.status IN (?, ?, ?) AND a.finished_at IS NOT NULL
		ORDER BY MAX(a.finished_at, COALESCE(a.confirmed_at, 0)) DESC, a.id DESC LIMIT ?`,
		string(job.StatusSubmitted), string(job.StatusConfirmed), string(job.StatusFailed), limit)
	if err != nil {
		return nil, err
	}
	var out []Activity
	for _, a := range apps {
		about := Activity{JobID: a.JobID, Company: a.Company, Title: a.Title}
		if !a.ConfirmedAt.IsZero() {
			confirmed := about
			confirmed.Kind, confirmed.At = ActivityConfirmed, a.ConfirmedAt
			out = append(out, confirmed)
		}
		about.Kind, about.At = ActivitySubmitted, a.FinishedAt
		if a.Status == job.StatusFailed {
			about.Kind, about.Detail = ActivityFailed, a.Detail
		}
		out = append(out, about)
	}
	return out, nil
}

func (s *Store) reviewActivity(ctx context.Context, limit int) ([]Activity, error) {
	return s.jobActivity(ctx, ActivityReview, `SELECT id, company, title, reason, updated_at FROM jobs WHERE status IN (?, ?)
		ORDER BY updated_at DESC, id DESC LIMIT ?`, string(job.StatusReviewGeo), string(job.StatusGapPartial), limit)
}

func (s *Store) replyActivity(ctx context.Context, limit int) ([]Activity, error) {
	return s.jobActivity(ctx, ActivityReply, `SELECT a.job_id, j.company, j.title, r.kind, r.received_at
		FROM replies r JOIN applications a ON a.id = r.application_id JOIN jobs j ON j.id = a.job_id WHERE r.kind != ?
		ORDER BY r.received_at DESC, r.rowid DESC LIMIT ?`, string(job.ReplyOther), limit)
}

func (s *Store) jobActivity(ctx context.Context, kind ActivityKind, query string, args ...any) ([]Activity, error) {
	rows, err := s.db.QueryContext(ctx, query, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []Activity
	for rows.Next() {
		a := Activity{Kind: kind}
		var at int64
		if err := rows.Scan(&a.JobID, &a.Company, &a.Title, &a.Detail, &at); err != nil {
			return nil, err
		}
		a.At = time.Unix(at, 0)
		out = append(out, a)
	}
	return out, rows.Err()
}

const collectionSpan = 10 * time.Minute

func (s *Store) collectionActivity(ctx context.Context, limit int) ([]Activity, error) {
	runs, err := s.latestRunsWithNewJobs(ctx, limit)
	if err != nil {
		return nil, err
	}
	var out []Activity
	var first time.Time
	for _, r := range slices.Backward(runs) {
		if len(out) == 0 || r.StartedAt.Sub(first) > collectionSpan {
			first = r.StartedAt
			out = append(out, Activity{Kind: ActivityNewJobs})
		}
		group := &out[len(out)-1]
		group.At = r.StartedAt
		group.Count += r.Inserted
		group.Sources = append(group.Sources, r.Source)
	}
	for i := range out {
		slices.Sort(out[i].Sources)
		out[i].Sources = slices.Compact(out[i].Sources)
	}
	return out, nil
}

type Collection struct {
	At      time.Time
	NewJobs int
}

func (s *Store) CollectionsSince(ctx context.Context, since time.Time) ([]Collection, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT started_at, inserted FROM source_runs WHERE started_at >= ?
		ORDER BY started_at, id`, since.Unix())
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []Collection
	for rows.Next() {
		var started int64
		var inserted int
		if err := rows.Scan(&started, &inserted); err != nil {
			return nil, err
		}
		at := time.Unix(started, 0)
		if len(out) == 0 || at.Sub(out[len(out)-1].At) > collectionSpan {
			out = append(out, Collection{At: at})
		}
		out[len(out)-1].NewJobs += inserted
	}
	return out, rows.Err()
}

func (s *Store) latestRunsWithNewJobs(ctx context.Context, collections int) ([]SourceRun, error) {
	rows, err := s.db.QueryContext(ctx, `SELECT source, started_at, inserted FROM source_runs WHERE inserted > 0
		ORDER BY started_at DESC, id DESC`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []SourceRun
	for gaps := 0; rows.Next(); {
		var r SourceRun
		var started int64
		if err := rows.Scan(&r.Source, &started, &r.Inserted); err != nil {
			return nil, err
		}
		r.StartedAt = time.Unix(started, 0)
		if len(out) > 0 && out[len(out)-1].StartedAt.Sub(r.StartedAt) > collectionSpan {
			if gaps++; gaps == collections {
				break
			}
		}
		out = append(out, r)
	}
	return out, rows.Err()
}
