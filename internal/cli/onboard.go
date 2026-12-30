package cli

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"slices"
	"strings"
	"time"

	"github.com/spf13/cobra"

	"github.com/httpepo/kalico/internal/app"
	"github.com/httpepo/kalico/internal/applicator"
	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/db"
	"github.com/httpepo/kalico/internal/llm"
	"github.com/httpepo/kalico/internal/mail"
	"github.com/httpepo/kalico/internal/matcher"
)

func newOnboardCmd(g *globals) *cobra.Command {
	var checkMail, asJSON bool
	cmd := &cobra.Command{
		Use:   "onboard",
		Short: "Prepare the local environment (configs, database, dependencies)",
		Long: `Creates the data/ directories, copies the config/*.example.yaml files that do not
exist yet, validates every configuration file, initializes the SQLite database
and checks the external dependencies (Google Chrome, typst, pdftotext, oMLX
and its model, the mailbox). Safe to run again at any time.

With --json it prints the same checks as one JSON object (schema 1) for the
macOS app.`,
		Args: cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			return runOnboard(cmd, g, checkMail, asJSON)
		},
	}
	cmd.Flags().BoolVar(&checkMail, "check-mail", false, "log in to the IMAP mailbox to verify the credentials")
	cmd.Flags().BoolVar(&asJSON, "json", false, "print the checks as JSON")
	return cmd
}

const onboardSchema = 1

type onboardReport struct {
	Schema int     `json:"schema"`
	Checks []check `json:"checks"`
}

type check struct {
	ID     string     `json:"id"`
	State  checkState `json:"state"`
	Detail string     `json:"detail"`
}

type checkState string

const (
	checkOK      checkState = "ok"
	checkProblem checkState = "problem"
	checkInfo    checkState = "info"
)

var checkMarks = map[checkState]string{checkOK: "✓", checkProblem: "✗", checkInfo: "•"}

type checklist struct {
	text   io.Writer
	checks []check
}

func (c *checklist) ok(id, format string, args ...any)   { c.add(id, checkOK, format, args...) }
func (c *checklist) bad(id, format string, args ...any)  { c.add(id, checkProblem, format, args...) }
func (c *checklist) info(id, format string, args ...any) { c.add(id, checkInfo, format, args...) }

func (c *checklist) add(id string, state checkState, format string, args ...any) {
	item := check{ID: id, State: state, Detail: fmt.Sprintf(format, args...)}
	c.checks = append(c.checks, item)
	c.printf("  %s %s\n", checkMarks[state], item.Detail)
}

func (c *checklist) printf(format string, args ...any) { fmt.Fprintf(c.text, format, args...) }

func (c *checklist) pending() int {
	n := 0
	for _, item := range c.checks {
		if item.State == checkProblem {
			n++
		}
	}
	return n
}

func runOnboard(cmd *cobra.Command, g *globals, checkMail, asJSON bool) error {
	ctx := cmd.Context()
	c := &checklist{text: cmd.OutOrStdout()}
	if asJSON {
		c.text = io.Discard
	}
	dir := g.configDir

	c.printf("Configuration (%s)\n", dir)
	for _, name := range []string{config.MasterCVFile, config.ProfileRulesFile, config.QAMemoryFile, config.EngineFile} {
		dst := filepath.Join(dir, name)
		src := filepath.Join(dir, configID(name)+".example.yaml")
		if fileExists(dst) {
			continue
		}
		data, err := os.ReadFile(src)
		if err != nil {
			c.bad(configID(name), "%s is missing and %s could not be read: %v", name, filepath.Base(src), err)
			continue
		}
		if err := os.WriteFile(dst, data, 0o600); err != nil {
			return err
		}
		c.info(configID(name), "created %s from the example — edit it", dst)
	}
	eng, err := config.LoadEngine(filepath.Join(dir, config.EngineFile))
	if err != nil {
		c.bad("engine", "%v", err)
		eng = config.DefaultEngine() // keep checking the rest with the defaults
	} else {
		c.ok("engine", "%s", config.EngineFile)
	}
	rulesCfg, err := config.LoadProfileRules(filepath.Join(dir, config.ProfileRulesFile))
	report(c, config.ProfileRulesFile, err)
	cv, err := config.LoadMasterCV(filepath.Join(dir, config.MasterCVFile))
	report(c, config.MasterCVFile, err)
	_, err = config.LoadQAMemory(filepath.Join(dir, config.QAMemoryFile))
	report(c, config.QAMemoryFile, err)

	c.printf("\nData\n")
	if err := app.EnsureDirs(eng.Paths); err != nil {
		return err
	}
	c.ok("data", "directories under %s", eng.Paths.DataDir)
	store, err := db.Open(ctx, eng.Paths.Database)
	if err != nil {
		c.bad("database", "database %s: %v", eng.Paths.Database, err)
	} else {
		defer store.Close()
		c.ok("database", "database %s (schema up to date)", eng.Paths.Database)
		seeds := 0
		for _, src := range []config.ATSSource{eng.Sources.Greenhouse, eng.Sources.Lever, eng.Sources.Ashby, eng.Sources.Workable,
			eng.Sources.SmartRecruiters, eng.Sources.Recruitee, eng.Sources.Personio, eng.Sources.Teamtailor} {
			if src.On() {
				seeds += len(src.Slugs)
			}
		}
		boards, _ := store.BoardCounts(ctx)
		total := 0
		for _, n := range boards {
			total += n
		}
		c.info("boards", "%d seed slugs in engine.yaml, %d company boards known (Common Crawl discovery adds more on `collect`)", seeds, total)
		if n, err := store.VisaSponsorCount(ctx); err == nil && n > 0 {
			c.ok("visa", "%d H-1B sponsors loaded", n)
		} else if rulesCfg != nil && needsVisa(rulesCfg) {
			c.bad("visa", "USCIS H-1B data not loaded: download the CSV from the H-1B Employer Data Hub and run `job-engine sync-visa-db --csv <file>`")
		}
	}
	checkESCO(c, eng.Matching.ESCOSkillsCSV, cv)

	c.printf("\nTools\n")
	checkTool(ctx, c, "typst", []string{"--version"}, "brew install typst")
	checkTool(ctx, c, "pdftotext", []string{"-v"}, "brew install poppler")
	if _, err := exec.LookPath("pandoc"); err == nil {
		checkTool(ctx, c, "pandoc", []string{"--version"}, "")
	} else {
		c.info("pandoc", "pandoc not found: optional, only for forms that refuse PDF resumes (brew install pandoc)")
	}
	if bin := applicator.FindChrome(eng.Browser.ChromePath); bin != "" {
		c.ok("browser", "browser %s", bin)
	} else {
		c.info("browser", "no local Chrome found: go-rod will download Chromium on first use (or install Google Chrome)")
	}

	c.printf("\nLocal AI (oMLX at %s)\n", eng.LLM.BaseURL)
	client := llm.New(eng.LLM.BaseURL, eng.LLM.ChatModel, eng.LLM.RerankerURL, 10*time.Second)
	client.APIKey = eng.LLM.APIKey
	models, err := client.Models(ctx)
	var refused *llm.APIError
	switch {
	case errors.As(err, &refused) && refused.Status == http.StatusUnauthorized:
		c.bad("model", "oMLX refused the API key (%s): copy it from the Security screen of the app, run "+
			"`security add-generic-password -U -s job-engine-omlx -a omlx -w` and set llm.api_key_command", refused.Message)
	case err != nil:
		c.bad("model", "oMLX: %v", err)
	case slices.Contains(models, eng.LLM.ChatModel):
		c.ok("model", "model %s", eng.LLM.ChatModel)
	default:
		c.bad("model", "model %s missing: download it in the oMLX app or set llm.chat_model (available: %s)", eng.LLM.ChatModel, strings.Join(models, ", "))
	}
	if eng.LLM.RerankerURL != "" {
		c.info("reranker", "reranker configured at %s", eng.LLM.RerankerURL)
	}

	c.printf("\nMailbox\n")
	if !eng.Mail.Configured() {
		c.bad("mailbox", "mail.* not configured in engine.yaml: needed for e-mail applications and Greenhouse security codes")
	} else if pw, err := eng.Mail.Password(ctx); err != nil {
		c.bad("mailbox", "%v", err)
	} else if checkMail {
		mc := &mail.Client{Cfg: mail.Config{Address: eng.Mail.Address, Username: eng.Mail.Username, Password: pw,
			IMAPHost: eng.Mail.IMAPHost, IMAPPort: eng.Mail.IMAPPort}}
		if err := mc.CheckIMAP(ctx); err != nil {
			c.bad("mailbox", "IMAP login failed: %v", err)
		} else {
			c.ok("mailbox", "IMAP login as %s", eng.Mail.Username)
		}
	} else {
		c.ok("mailbox", "%s (password found; use --check-mail to test the login)", eng.Mail.Address)
	}

	if asJSON {
		return printJSON(cmd, onboardReport{Schema: onboardSchema, Checks: c.checks})
	}
	c.printf("\n")
	if c.pending() == 0 {
		c.printf("Ready. Next: job-engine collect && job-engine match, then job-engine apply --dry-run.\n")
		if cv != nil {
			c.printf("Applying as %s <%s>.\n", cv.Personal.Name, cv.Personal.Email)
		}
		return nil
	}
	c.printf("%d item(s) need attention (✗ above). Run `job-engine onboard` again after fixing them.\n", c.pending())
	return nil
}

func configID(file string) string { return strings.TrimSuffix(file, ".yaml") }

// checkESCO reports the optional ESCO v1.2.1 taxonomy (documentation §3).
func checkESCO(c *checklist, path string, cv *config.MasterCV) {
	switch {
	case path == "":
		c.info("esco", "ESCO taxonomy not configured (optional): set matching.esco_skills_csv")
	case !fileExists(path):
		c.info("esco", "ESCO taxonomy missing at %s (optional): esco.ec.europa.eu → Download → version \"ESCO dataset - v1.2.1\", "+
			"content \"classification\", language \"en\", file type \"csv\"; unzip and copy skills_en.csv there", path)
	default:
		n, err := matcher.NewOntology(cv).LoadESCO(path)
		if err != nil {
			c.bad("esco", "ESCO taxonomy %s: %v", path, err)
			return
		}
		c.ok("esco", "ESCO taxonomy: %d synonyms added from %s", n, path)
	}
}

func report(c *checklist, name string, err error) {
	if err != nil {
		c.bad(configID(name), "%v", err)
		return
	}
	c.ok(configID(name), "%s", name)
}

func needsVisa(r *config.ProfileRules) bool {
	for _, city := range r.WorkplaceRules.OnsiteOrHybrid.Allowed {
		if city.RequireVisaSponsorship && city.VisaCheckMode != config.VisaMentionOnly {
			return true
		}
	}
	return false
}

func checkTool(ctx context.Context, c *checklist, bin string, args []string, hint string) {
	path, err := exec.LookPath(bin)
	if err != nil {
		c.bad(bin, "%s not found: %s", bin, hint)
		return
	}
	ctx, cancel := context.WithTimeout(ctx, 10*time.Second)
	defer cancel()
	var out bytes.Buffer
	cmd := exec.CommandContext(ctx, path, args...)
	cmd.Stdout, cmd.Stderr = &out, &out
	cmd.Run()
	line := strings.TrimSpace(strings.SplitN(out.String(), "\n", 2)[0])
	c.ok(bin, "%s (%s)", bin, line)
}
