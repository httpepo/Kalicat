package cli

import (
	"errors"
	"fmt"
	"log/slog"
	"path/filepath"
	"strings"
	"time"

	"github.com/spf13/cobra"

	"github.com/httpepo/kalico/internal/app"
	"github.com/httpepo/kalico/internal/applicator"
	"github.com/httpepo/kalico/internal/collector"
	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/db"
)

// errRestart ends a long-running command after the binary or a config file
// changed; launchd (KeepAlive on a failed exit) starts the new version.
var errRestart = errors.New("binary or configuration changed: exiting so launchd restarts the cycle")

func newCycleCmd(g *globals) *cobra.Command {
	var every time.Duration
	var limit, count int
	cmd := &cobra.Command{
		Use:   "cycle",
		Short: "Collect then match on a fixed interval (what launchd keeps running)",
		Long: `Runs collect followed by match every --every until stopped; this is the
com.jobengine.collect LaunchAgent (launchd install --interval). Keeping the
timer here instead of in launchd means no cycle is silently skipped.

After match it reads the answers of the companies in the engine's mailbox. The
local model tells interviews, offers and rejections apart, which moves the card
on the board (job-engine applications), and an alert tells you about each one.

While it runs on AC power it keeps the Mac awake (application.keep_awake), and
it exits when the binary or a config file changes so launchd starts the new
version.`,
		Args: cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			if every < 5*time.Minute {
				return fmt.Errorf("--every %s is too short (minimum 5m)", every)
			}
			changed := watchFiles(watchedPaths(g)...)
			if eng, err := config.LoadEngine(filepath.Join(g.configDir, config.EngineFile)); err == nil && eng.Application.KeepAwakeOn() {
				release := applicator.KeepAwakeOnPower()
				defer release()
			}
			ctx := cmd.Context()
			for n := 1; ; n++ {
				start := time.Now()
				printf(cmd, "=== cycle %s\n", start.Format("2006-01-02 15:04:05"))
				saveCycle(cmd, g, db.Cycle{StartedAt: start})
				release := applicator.KeepAwake() // a collection or inference is not cut by sleep
				var failures []string
				note := func(step string, err error) {
					if err != nil {
						failures = append(failures, fmt.Sprintf("%s failed: %v", step, err))
						printf(cmd, "%s\n", failures[len(failures)-1])
					}
				}
				note("collect", collectOnce(cmd, g, collector.Options{}))
				if ctx.Err() == nil {
					note("match", matchOnce(cmd, g, limit))
				}
				if ctx.Err() == nil {
					note("replies", repliesOnce(cmd, g))
				}
				release()
				if ctx.Err() == nil {
					saveCycle(cmd, g, db.Cycle{StartedAt: start, FinishedAt: time.Now(), NextAt: start.Add(every),
						Error: strings.ReplaceAll(strings.Join(failures, "\n"), "\n"+app.OnboardHint, "")})
				}
				if count > 0 && n >= count {
					return nil
				}
				for next := start.Add(every); time.Now().Before(next); {
					if changed() {
						return errRestart
					}
					select {
					case <-ctx.Done():
						return nil
					case <-time.After(min(30*time.Second, time.Until(next))):
					}
				}
				if changed() {
					return errRestart
				}
			}
		},
	}
	cmd.Flags().DurationVar(&every, "every", time.Hour, "time between the starts of two cycles (minimum 5m)")
	cmd.Flags().IntVar(&limit, "limit", 20, "match --limit of each cycle")
	cmd.Flags().IntVar(&count, "count", 0, "stop after this many cycles (0 = run until stopped)")
	return cmd
}

func repliesOnce(cmd *cobra.Command, g *globals) error {
	a, err := g.open(cmd, config.Needs{})
	if err != nil {
		return err
	}
	defer a.Close()
	reader, err := a.ReplyReader(cmd.Context())
	if err != nil || reader == nil {
		return err
	}
	return reader.Check(cmd.Context())
}

func saveCycle(cmd *cobra.Command, g *globals, c db.Cycle) {
	a, err := g.open(cmd, config.Needs{})
	if err == nil {
		err = errors.Join(a.Store.SaveCycle(cmd.Context(), c), a.Close())
	}
	if err != nil {
		slog.Warn("cycle not saved for status", "err", err)
	}
}
