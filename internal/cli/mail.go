package cli

import (
	"cmp"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	netmail "net/mail"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/spf13/cobra"

	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/mail"
)

const mailSchema = 1

var (
	mailPassword = keychainItem{service: "job-engine-mail", account: "engine"}
	checkIMAP    = (*mail.Client).CheckIMAP
)

type mailReport struct {
	Schema   int    `json:"schema"`
	Address  string `json:"address"`
	IMAPHost string `json:"imap_host"`
	SMTPHost string `json:"smtp_host"`
}

func newMailCmd(g *globals) *cobra.Command {
	var asJSON bool
	connect := &cobra.Command{
		Use:   "connect",
		Short: "Log in to a mailbox and make it the one of the engine",
		Long: `Reads {"address": ..., "password": ...} from stdin and logs in to the mailbox.
Only a login that works is stored: the password in the macOS Keychain, the
address and the servers in config/engine.yaml, whose mail.password_command then
reads that password. Use an app password, not the one of the account.

The servers come from the domain of the address: Gmail, iCloud, Outlook, Yahoo,
Fastmail and Zoho are known, and any other domain gets imap.<domain> and
smtp.<domain>. An address of the domain already in engine.yaml keeps the servers
written there. The LaunchAgents restart by themselves with the new mailbox.`,
		Args: cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			address, password, err := readLogin(cmd.InOrStdin())
			if err != nil {
				return err
			}
			m, err := connectMail(cmd.Context(), g, address, password)
			if err != nil {
				return err
			}
			return printMail(cmd, m, asJSON)
		},
	}
	check := &cobra.Command{
		Use:   "check",
		Short: "Log in to the mailbox of engine.yaml",
		Args:  cobra.NoArgs,
		RunE: func(cmd *cobra.Command, _ []string) error {
			eng, err := config.LoadEngine(filepath.Join(g.configDir, config.EngineFile))
			if err != nil {
				return err
			}
			if !eng.Mail.Configured() {
				return errors.New("the mailbox is not configured in engine.yaml: use mail connect")
			}
			password, err := eng.Mail.Password(cmd.Context())
			if err != nil {
				return err
			}
			if err := logIn(cmd.Context(), eng.Mail, password); err != nil {
				return err
			}
			return printMail(cmd, eng.Mail, asJSON)
		},
	}
	cmd := &cobra.Command{Use: "mail", Short: "Connect and check the mailbox of the engine"}
	cmd.PersistentFlags().BoolVar(&asJSON, "json", false, "print the mailbox as JSON")
	cmd.AddCommand(connect, check)
	return cmd
}

func readLogin(in io.Reader) (address, password string, err error) {
	var login struct {
		Address  string `json:"address"`
		Password string `json:"password"`
	}
	dec := json.NewDecoder(in)
	dec.DisallowUnknownFields()
	if dec.Decode(&login) != nil {
		return "", "", errors.New(`stdin must have {"address": ..., "password": ...}`)
	}
	address = strings.TrimSpace(login.Address)
	if parsed, err := netmail.ParseAddress(address); err != nil || parsed.Address != address {
		return "", "", fmt.Errorf("%q is not an e-mail address", address)
	}
	password, err = readSecret("password", login.Password)
	return address, password, err
}

func connectMail(ctx context.Context, g *globals, address, password string) (config.Mail, error) {
	path := filepath.Join(g.configDir, config.EngineFile)
	eng, err := config.LoadEngine(path)
	if err != nil {
		return config.Mail{}, err
	}
	m := eng.Mail
	useMailbox(&m, address)
	if err := logIn(ctx, m, password); err != nil {
		return m, err
	}
	former, _ := secretOf(ctx, mailPassword.command())
	if err := mailPassword.store(ctx, password); err != nil {
		return m, err
	}
	readsIt := gives(ctx, m.PasswordCommand, password)
	if err := editEngine(g.configDir, func(e *config.Engine) error {
		useMailbox(&e.Mail, address)
		if !readsIt {
			e.Mail.PasswordCommand = mailPassword.command()
		}
		return nil
	}); err != nil {
		if former != "" {
			err = errors.Join(err, mailPassword.store(ctx, former))
		}
		return m, err
	}
	return m, os.Chtimes(path, time.Time{}, time.Now())
}

func useMailbox(m *config.Mail, address string) {
	if !strings.EqualFold(domainOf(m.Address), domainOf(address)) || m.IMAPHost == "" || m.SMTPHost == "" {
		servers := mail.ServersOf(domainOf(address))
		m.IMAPHost, m.IMAPPort, m.SMTPHost, m.SMTPPort = servers.IMAP, mail.IMAPPort, servers.SMTP, mail.SMTPPort
	}
	if m.Address != address {
		m.Address, m.Username = address, ""
	}
}

func domainOf(address string) string { return address[strings.LastIndex(address, "@")+1:] }

func logIn(ctx context.Context, m config.Mail, password string) error {
	client := &mail.Client{Cfg: mail.Config{Address: m.Address, Username: cmp.Or(m.Username, m.Address), Password: password,
		IMAPHost: m.IMAPHost, IMAPPort: m.IMAPPort}}
	if err := checkIMAP(client, ctx); err != nil {
		return fmt.Errorf("IMAP login failed: %s", hide(password, err.Error()))
	}
	return nil
}

func printMail(cmd *cobra.Command, m config.Mail, asJSON bool) error {
	if asJSON {
		return printJSON(cmd, mailReport{Schema: mailSchema, Address: m.Address, IMAPHost: m.IMAPHost, SMTPHost: m.SMTPHost})
	}
	printf(cmd, "logged in as %s (IMAP %s, SMTP %s)\n", m.Address, m.IMAPHost, m.SMTPHost)
	return nil
}
