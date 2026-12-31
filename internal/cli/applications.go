package cli

import (
	"errors"
	"fmt"
	"io"
	"net/url"
	"os"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/spf13/cobra"

	"github.com/httpepo/kalico/internal/app"
	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/db"
	"github.com/httpepo/kalico/internal/job"
	"github.com/httpepo/kalico/internal/textutil"
)

const (
	applicationsSchema = 1
	maxNoteCharacters  = 4000
)

type applicationsReport struct {
	Schema       int       `json:"schema"`
	GeneratedAt  time.Time `json:"generated_at"`
	CooldownDays int       `json:"cooldown_days"`
	Applications []db.Card `json:"applications"`
}

func newApplicationsCmd(g *globals) *cobra.Command {
	var asJSON bool
	cmd := &cobra.Command{
		Use:   "applications",
		Short: "Show the applications sent as a board you can edit",
		Long: `Lists the applications sent, by the engine or by hand, newest first. Each one is
in a column: sent, confirmed, interview, offer or closed.

An application starts in sent, goes to confirmed when the company's confirmation
e-mail arrives, and to interview, offer or closed when the company answers. Once
you move it, it stays where you put it. After a month without news it expires and
goes to closed, until the company answers or you move it. The column and the note
are yours: they change neither the daily cap nor the company cooldown
(application.company_cooldown_days).

--json prints the board as one JSON object (schema 1) for the macOS app.`,
		Args: cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			a, err := g.open(cmd, config.Needs{})
			if err != nil {
				return err
			}
			defer a.Close()
			return printApplications(cmd, a, asJSON)
		},
	}
	cmd.Flags().BoolVar(&asJSON, "json", false, "print the board as JSON")

	move := &cobra.Command{
		Use:   "move <application id> <sent|confirmed|interview|offer|closed>",
		Short: "Put an application in a column",
		Args:  cobra.ExactArgs(2),
		RunE: func(cmd *cobra.Command, args []string) error {
			to, err := job.ParseColumn(args[1])
			if err != nil {
				return err
			}
			return editApplication(cmd, g, args[0], "moved to "+args[1], func(s *db.Store, id int64) error {
				return s.MoveCard(cmd.Context(), id, to)
			})
		},
	}

	note := &cobra.Command{
		Use:   "note <application id>",
		Short: "Replace the note of an application with the text on stdin",
		Long: fmt.Sprintf(`Replaces the note of an application with the text on stdin, up to %d
characters. An empty text clears the note.`, maxNoteCharacters),
		Args: cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			return editApplication(cmd, g, args[0], "note saved", func(s *db.Store, id int64) error {
				text, err := readNote(cmd.InOrStdin())
				if err != nil {
					return err
				}
				return s.SetCardNote(cmd.Context(), id, text)
			})
		},
	}

	var f addFlags
	add := &cobra.Command{
		Use:   "add --company <name> --title <title>",
		Short: "Add an application you made outside Kalicat",
		Long: `Adds an application you made yourself to a job Kalicat never found, and prints its
id. For a job Kalicat found, use mark-applied. The company cooldown starts on
--date, and the daily cap ignores the application. A posting collected later for
the same company and title is merged into it. A text piped to stdin becomes the
note.

For an application an earlier Kalicat sent, say how with --channel: it counts as
one of the engine's own. --confirmed is the day the company confirmed it.`,
		Args: cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			text, err := readPipedNote(cmd.InOrStdin())
			if err != nil {
				return err
			}
			a, err := g.open(cmd, config.Needs{})
			if err != nil {
				return err
			}
			defer a.Close()
			byHand, err := f.parse(boardNow(a))
			if err != nil {
				return err
			}
			byHand.Note = text
			id, err := a.Store.AddCard(cmd.Context(), byHand)
			if err != nil {
				return err
			}
			printf(cmd, "%d\n", id)
			return nil
		},
	}
	add.Flags().StringVar(&f.company, "company", "", "company name (required)")
	add.Flags().StringVar(&f.title, "title", "", "job title (required)")
	add.Flags().StringVar(&f.link, "link", "", "http or https address of the posting")
	add.Flags().StringVar(&f.date, "date", "", "day you applied, YYYY-MM-DD (default today)")
	add.Flags().StringVar(&f.column, "column", "", "sent, confirmed, interview, offer or closed (default sent)")
	add.Flags().StringVar(&f.channel, "channel", job.ChannelManual, "how it was sent: manual, email or the site, like greenhouse")
	add.Flags().StringVar(&f.confirmed, "confirmed", "", "day the company confirmed it, YYYY-MM-DD")

	remove := &cobra.Command{
		Use:   "remove <application id>",
		Short: "Delete an application added with `applications add`",
		Args:  cobra.ExactArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			return editApplication(cmd, g, args[0], "removed", func(s *db.Store, id int64) error {
				return s.RemoveCard(cmd.Context(), id)
			})
		},
	}

	cmd.AddCommand(move, note, add, remove)
	return cmd
}

func printApplications(cmd *cobra.Command, a *app.App, asJSON bool) error {
	cards, err := a.Store.Cards(cmd.Context())
	if err != nil {
		return err
	}
	now := boardNow(a)
	for i := range cards {
		c := &cards[i]
		c.AppliedAt, c.ConfirmedAt = c.AppliedAt.In(now.Location()), c.ConfirmedAt.In(now.Location())
		c.Reply.ReceivedAt = c.Reply.ReceivedAt.In(now.Location())
	}
	if asJSON {
		return printJSON(cmd, applicationsReport{Schema: applicationsSchema, GeneratedAt: now.Truncate(time.Second),
			CooldownDays: a.Engine().Application.CooldownDays, Applications: cards})
	}
	if len(cards) == 0 {
		printf(cmd, "no applications yet\n")
		return nil
	}
	w := table(cmd.OutOrStdout())
	fmt.Fprintln(w, "ID\tCOLUMN\tAGE\tCOMPANY\tTITLE\tCHANNEL\tNOTE")
	for _, c := range cards {
		column := string(c.Column)
		if c.Expired {
			column += " (expired)"
		}
		fmt.Fprintf(w, "%d\t%s\t%s\t%s\t%s\t%s\t%s\n", c.ID, column, age(now, c.AppliedAt), textutil.Truncate(c.Company, 24),
			textutil.Truncate(c.Title, 40), c.Channel, textutil.Truncate(strings.Join(strings.Fields(c.Note), " "), 60))
	}
	return w.Flush()
}

func boardNow(a *app.App) time.Time {
	loc := time.Local
	if r, err := config.LoadProfileRules(a.Config.Path(config.ProfileRulesFile)); err == nil {
		loc = r.Freshness.Location()
	}
	return a.Store.Now().In(loc)
}

func editApplication(cmd *cobra.Command, g *globals, arg, done string, edit func(s *db.Store, id int64) error) error {
	id, err := strconv.ParseInt(arg, 10, 64)
	if err != nil || id <= 0 {
		return fmt.Errorf("%q is not an application id", arg)
	}
	a, err := g.open(cmd, config.Needs{})
	if err != nil {
		return err
	}
	defer a.Close()
	if err := edit(a.Store, id); err != nil {
		return fmt.Errorf("application #%d: %w", id, err)
	}
	printf(cmd, "application #%d: %s\n", id, done)
	return nil
}

func readNote(in io.Reader) (string, error) {
	text, err := io.ReadAll(in)
	if err != nil {
		return "", fmt.Errorf("note: %w", err)
	}
	note := strings.TrimSpace(string(text))
	if n := utf8.RuneCountInString(note); n > maxNoteCharacters {
		return "", fmt.Errorf("the note has %d characters, the limit is %d", n, maxNoteCharacters)
	}
	return note, nil
}

func readPipedNote(in io.Reader) (string, error) {
	if f, ok := in.(*os.File); ok {
		if info, err := f.Stat(); err == nil && info.Mode()&os.ModeCharDevice != 0 {
			return "", nil
		}
	}
	return readNote(in)
}

type addFlags struct {
	company, title, link, date, column, channel, confirmed string
}

func (f addFlags) parse(now time.Time) (db.AppliedByHand, error) {
	a := db.AppliedByHand{Company: strings.TrimSpace(f.company), Title: strings.TrimSpace(f.title),
		Link: strings.TrimSpace(f.link)}
	if job.CompanyKey(a.Company) == "" || a.Title == "" {
		return a, errors.New("give the --company and the --title")
	}
	if a.Link != "" && !isWebLink(a.Link) {
		return a, fmt.Errorf("--link %q is not an http or https address", a.Link)
	}
	var err error
	if f.column != "" {
		if a.Stage, err = job.ParseColumn(f.column); err != nil {
			return a, err
		}
	}
	if f.channel != "" {
		if a.Channel, err = job.ParseChannel(f.channel); err != nil {
			return a, err
		}
	}
	if a.AppliedAt, err = pastDay("--date", f.date, now); err != nil || f.confirmed == "" {
		return a, err
	}
	if a.ConfirmedAt, err = pastDay("--confirmed", f.confirmed, now); err == nil && a.ConfirmedAt.Before(a.AppliedAt) {
		err = fmt.Errorf("--confirmed %s is before the application", f.confirmed)
	}
	return a, err
}

func pastDay(flag, value string, now time.Time) (time.Time, error) {
	if value == "" || value == now.Format(time.DateOnly) {
		return now, nil
	}
	day, err := time.ParseInLocation(time.DateOnly, value, now.Location())
	if err != nil {
		return day, fmt.Errorf("%s %q is not a day as YYYY-MM-DD", flag, value)
	}
	if day.After(now) {
		return day, fmt.Errorf("%s %s is in the future", flag, value)
	}
	return day, nil
}

func isWebLink(s string) bool {
	u, err := url.Parse(s)
	return err == nil && (u.Scheme == "http" || u.Scheme == "https") && u.Host != ""
}
