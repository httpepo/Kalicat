package cli

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"io"
	"os/exec"
	"path/filepath"
	"strings"
	"unicode"

	"github.com/spf13/cobra"

	"github.com/httpepo/kalico/internal/config"
)

const longestSecret = 2000

type keychainItem struct{ service, account string }

var omlxKey = keychainItem{service: "job-engine-omlx", account: "omlx"}

var security = func(command string) error {
	cmd := exec.Command("/usr/bin/security", "-i")
	cmd.Stdin = strings.NewReader(command)
	if out, err := cmd.CombinedOutput(); err != nil {
		return fmt.Errorf("%w %s", err, strings.Join(strings.Fields(string(out)), " "))
	}
	return nil
}

func newSecretCmd(g *globals) *cobra.Command {
	set := &cobra.Command{
		Use:   "set omlx",
		Short: "Store the oMLX key, read from stdin, in the Keychain",
		Long: `Stores the API key of oMLX in the macOS Keychain and makes llm.api_key_command of
config/engine.yaml read it. A key that oMLX refuses is not stored; when oMLX is
closed the key is stored unchecked. The key goes on stdin, never as an argument,
and nothing is printed. It is on the Security screen of the oMLX app:

  pbpaste | job-engine secret set omlx`,
		Args: func(_ *cobra.Command, args []string) error {
			if len(args) != 1 || args[0] != "omlx" {
				return errors.New("use secret set omlx, with the key on stdin")
			}
			return nil
		},
		RunE: func(cmd *cobra.Command, _ []string) error {
			text, err := io.ReadAll(cmd.InOrStdin())
			if err != nil {
				return err
			}
			key, err := readSecret("key", string(text))
			if err != nil {
				return err
			}
			return setModelKey(cmd.Context(), g, key)
		},
	}
	cmd := &cobra.Command{Use: "secret", Short: "Store secrets in the macOS Keychain"}
	cmd.AddCommand(set)
	return cmd
}

func setModelKey(ctx context.Context, g *globals, key string) error {
	eng, err := config.LoadEngine(filepath.Join(g.configDir, config.EngineFile))
	if err != nil {
		return err
	}
	if why := keyRefusal(ctx, eng.LLM, key); why != "" {
		return fmt.Errorf("oMLX refused this key: %s", why)
	}
	if err := omlxKey.store(ctx, key); err != nil {
		return err
	}
	if gives(ctx, eng.LLM.APIKeyCommand, key) {
		return nil
	}
	return editEngine(g.configDir, func(e *config.Engine) error {
		e.LLM.APIKeyCommand = omlxKey.command()
		return nil
	})
}

func readSecret(name, text string) (string, error) {
	secret := strings.TrimSpace(strings.Map(plainSpace, text))
	switch {
	case secret == "":
		return "", fmt.Errorf("the %s is empty", name)
	case strings.ContainsAny(secret, "\r\n"):
		return "", fmt.Errorf("the %s has a line break", name)
	case strings.ContainsFunc(secret, func(r rune) bool { return r < ' ' || r > '~' }):
		return "", fmt.Errorf("the %s has a character that the Keychain gives back changed: only ASCII characters work", name)
	case len(secret) > longestSecret:
		return "", fmt.Errorf("the %s is longer than %d characters", name, longestSecret)
	}
	return secret, nil
}

func plainSpace(r rune) rune {
	if r > '~' && unicode.IsSpace(r) {
		return ' '
	}
	return r
}

var keyRefusal = func(ctx context.Context, l config.LLM, key string) string {
	if r := askModels(ctx, l, key, nil); r.State == modelsUnauthorized {
		return cmp.Or(r.Detail, "it gave no reason")
	}
	return ""
}

func (k keychainItem) command() string {
	return fmt.Sprintf("security find-generic-password -s %s -a %s -w", k.service, k.account)
}

func gives(ctx context.Context, command, secret string) bool {
	given, err := secretOf(ctx, command)
	return err == nil && given == secret
}

func secretOf(ctx context.Context, command string) (string, error) {
	return config.LLM{APIKeyCommand: command}.APIKey(ctx)
}

func (k keychainItem) store(ctx context.Context, secret string) error {
	quoted := `"` + strings.NewReplacer(`\`, `\\`, `"`, `\"`).Replace(secret) + `"`
	if err := security(fmt.Sprintf("add-generic-password -U -s %s -a %s -w %s\n", k.service, k.account, quoted)); err != nil {
		return fmt.Errorf("the Keychain did not store it: %s", hide(secret, err.Error()))
	}
	if !gives(ctx, k.command(), secret) {
		return errors.New("the Keychain stored it but did not give it back")
	}
	return nil
}
