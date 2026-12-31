package cli

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net/http"
	"path/filepath"
	"strings"
	"time"

	"github.com/spf13/cobra"

	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/llm"
)

const modelsSchema = 1

type modelsState string

const (
	modelsReady        modelsState = "ready"
	modelsUnauthorized modelsState = "unauthorized"
	modelsUnreachable  modelsState = "unreachable"
)

type modelsReport struct {
	Schema      int         `json:"schema"`
	State       modelsState `json:"state"`
	Detail      string      `json:"detail"`
	Current     string      `json:"current"`
	Recommended string      `json:"recommended"`
	Models      []string    `json:"models"`
}

func newModelsCmd(g *globals) *cobra.Command {
	var asJSON bool
	cmd := &cobra.Command{
		Use:   "models",
		Short: "List the models downloaded in oMLX and the one in use",
		Long: `Asks oMLX (llm.base_url) which models it has and marks the one in use
(llm.chat_model). When oMLX is closed or refuses the key, it says so and still
exits 0. settings set llm.chat_model=<model> changes the model.

With --json it prints one JSON object (schema 1) for the macOS app.`,
		Args: cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			eng, err := config.LoadEngine(filepath.Join(g.configDir, config.EngineFile))
			if err != nil {
				return err
			}
			r := readModels(cmd.Context(), eng.LLM)
			if asJSON {
				return printJSON(cmd, r)
			}
			writeModelsText(cmd.OutOrStdout(), eng.LLM.BaseURL, r)
			return nil
		},
	}
	cmd.Flags().BoolVar(&asJSON, "json", false, "print the models as JSON")
	return cmd
}

func readModels(ctx context.Context, l config.LLM) modelsReport {
	key, err := l.APIKey(ctx)
	return askModels(ctx, l, key, err)
}

func askModels(ctx context.Context, l config.LLM, key string, noKey error) modelsReport {
	r := modelsReport{Schema: modelsSchema, State: modelsReady, Current: l.ChatModel,
		Recommended: config.DefaultEngine().LLM.ChatModel, Models: []string{}}
	client := llm.New(l.BaseURL, l.ChatModel, "", 10*time.Second)
	client.APIKey = func(context.Context) (string, error) { return key, nil }
	models, err := client.Models(ctx)
	var refused *llm.APIError
	switch {
	case errors.As(err, &refused) && (refused.Status == http.StatusUnauthorized || refused.Status == http.StatusForbidden):
		r.State, r.Detail = modelsUnauthorized, hide(key, refused.Message)
		if noKey != nil {
			r.Detail += fmt.Sprintf(" (%v)", noKey)
		}
	case err != nil:
		r.State, r.Detail = modelsUnreachable, hide(key, err.Error())
	default:
		r.Models = append(r.Models, models...)
	}
	return r
}

func hide(secret, text string) string {
	if secret == "" {
		return text
	}
	return strings.ReplaceAll(text, secret, "***")
}

func writeModelsText(out io.Writer, address string, r modelsReport) {
	fmt.Fprintf(out, "oMLX at %s: %s\n", address, r.State)
	if r.Detail != "" {
		fmt.Fprintf(out, "  %s\n", r.Detail)
	}
	for _, m := range r.Models {
		mark, note := " ", ""
		if m == r.Current {
			mark = "*"
		}
		if m == r.Recommended {
			note = " (recommended)"
		}
		fmt.Fprintf(out, "%s %s%s\n", mark, m, note)
	}
}
