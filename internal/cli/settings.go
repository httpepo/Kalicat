package cli

import (
	"context"
	"fmt"
	"io"
	"path/filepath"
	"strings"

	"github.com/spf13/cobra"

	"github.com/httpepo/kalico/internal/applicator"
	"github.com/httpepo/kalico/internal/config"
)

const settingsSchema = 1

func newSettingsCmd(g *globals) *cobra.Command {
	var asJSON bool
	show := &cobra.Command{
		Use:   "show",
		Short: "Print the settings in use, defaults included",
		Long: `Prints the settings of config/engine.yaml that settings set can change, with the
defaults of those the file leaves out. It also says whether the commands of the
oMLX key and of the mail password give a secret (never the secret), which
browser was found and which mailbox is configured.`,
		Args: cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			return printSettings(cmd, g, asJSON)
		},
	}
	var keys []string
	for _, s := range config.EngineSettings {
		keys = append(keys, "  "+s.Key)
	}
	set := &cobra.Command{
		Use:   "set <key>=<value>...",
		Short: "Change settings of engine.yaml",
		Long: `Changes these settings in config/engine.yaml and prints the result:

` + strings.Join(keys, "\n") + `

The settings of one call change together or not at all. Only their values change
in the file: the comments, blank lines and key order stay. The LaunchAgents
restart by themselves with the new settings.`,
		Args: cobra.MinimumNArgs(1),
		RunE: func(cmd *cobra.Command, args []string) error {
			if err := editEngine(g.configDir, func(e *config.Engine) error {
				for _, pair := range args {
					if err := e.Set(pair); err != nil {
						return err
					}
				}
				return nil
			}); err != nil {
				return err
			}
			return printSettings(cmd, g, asJSON)
		},
	}
	cmd := &cobra.Command{Use: "settings", Short: "Read and change the settings of engine.yaml"}
	cmd.PersistentFlags().BoolVar(&asJSON, "json", false, "print the settings as JSON")
	cmd.AddCommand(show, set)
	return cmd
}

type setting struct {
	key   string
	value any
}

func printSettings(cmd *cobra.Command, g *globals, asJSON bool) error {
	eng, err := config.LoadEngine(filepath.Join(g.configDir, config.EngineFile))
	if err != nil {
		return err
	}
	settings := currentSettings(cmd.Context(), eng)
	if asJSON {
		return printJSON(cmd, settingsReport(settings))
	}
	return writeSettingsText(cmd.OutOrStdout(), settings)
}

func currentSettings(ctx context.Context, eng *config.Engine) []setting {
	var settings []setting
	for _, s := range config.EngineSettings {
		settings = append(settings, setting{s.Key, s.Value(eng)})
	}
	key, noKey := eng.LLM.APIKey(ctx)
	_, noPassword := eng.Mail.Password(ctx)
	browser := applicator.FindChrome(eng.Browser.ChromePath)
	if !config.IsProgram(browser) {
		browser = ""
	}
	return append(settings,
		setting{"llm.has_key", noKey == nil && key != ""},
		setting{"browser.found", browser},
		setting{"mail.address", eng.Mail.Address},
		setting{"mail.is_configured", eng.Mail.Configured()},
		setting{"mail.has_password", noPassword == nil})
}

func settingsReport(settings []setting) map[string]any {
	report := map[string]any{"schema": settingsSchema}
	for _, s := range settings {
		section, name, _ := strings.Cut(s.key, ".")
		values, ok := report[section].(map[string]any)
		if !ok {
			values = map[string]any{}
			report[section] = values
		}
		values[name] = s.value
	}
	return report
}

func writeSettingsText(out io.Writer, settings []setting) error {
	w := table(out)
	for _, s := range settings {
		fmt.Fprintf(w, "%s\t%v\n", s.key, s.value)
	}
	return w.Flush()
}
