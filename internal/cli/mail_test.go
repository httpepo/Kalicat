package cli

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/emersion/go-imap/v2"
	"github.com/emersion/go-imap/v2/imapserver"
	"github.com/emersion/go-imap/v2/imapserver/imapmemserver"

	"github.com/httpepo/kalico/internal/mail"
)

const (
	testPassword      = "abcd efgh ijkl mnop"
	readsThePassword  = "security find-generic-password -s job-engine-mail -a engine -w"
	exampleOfTheItem  = "security find-generic-password -s job-engine-mail -w"
	passwordInTheFile = "\n  password_command: \"" + readsThePassword + "\"\n"
)

func imapServer(t *testing.T, users ...string) (port int) {
	t.Helper()
	old := checkIMAP
	t.Cleanup(func() { checkIMAP = old })
	checkIMAP = func(c *mail.Client, ctx context.Context) error {
		c.Cfg.Insecure = true
		return c.CheckIMAP(ctx)
	}
	memory := imapmemserver.New()
	for _, name := range users {
		user := imapmemserver.NewUser(name, testPassword)
		if err := user.Create("INBOX", nil); err != nil {
			t.Fatal(err)
		}
		memory.AddUser(user)
	}
	server := imapserver.New(&imapserver.Options{
		NewSession: func(*imapserver.Conn) (imapserver.Session, *imapserver.GreetingData, error) {
			return memory.NewSession(), nil, nil
		},
		Caps:         imap.CapSet{imap.CapIMAP4rev1: {}},
		InsecureAuth: true,
	})
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	go server.Serve(listener)
	t.Cleanup(func() { server.Close() })
	return listener.Addr().(*net.TCPAddr).Port
}

func recordLogins(t *testing.T, answer error) *[]mail.Config {
	t.Helper()
	old := checkIMAP
	t.Cleanup(func() { checkIMAP = old })
	var logins []mail.Config
	checkIMAP = func(c *mail.Client, _ context.Context) error {
		logins = append(logins, c.Cfg)
		return answer
	}
	return &logins
}

func login(address, password string) string {
	data, _ := json.Marshal(map[string]string{"address": address, "password": password})
	return string(data)
}

func TestMailConnectGolden(t *testing.T) {
	newFakeKeychain(t)
	recordLogins(t, nil)
	dir, _ := secretProject(t, "mail:\n  address: \"engine@example.com\"\n")
	out, _, err := runInput(t, dir, login("ana@prado.test", testPassword), "mail", "connect", "--json")
	if err != nil {
		t.Fatal(err)
	}
	golden(t, "mail.golden.json", []byte(out))
	checked, _, err := runInput(t, dir, "", "mail", "check", "--json")
	if err != nil || checked != out {
		t.Errorf("mail check printed %s, %v; want what mail connect printed", checked, err)
	}
}

func TestMailConnectLogsInBeforeItStores(t *testing.T) {
	keychain := newFakeKeychain(t)
	port := imapServer(t, "ana@souza.test")
	engine := fmt.Sprintf(`# Kept.
mail:
  address: "old@souza.test"   # the mailbox of the engine
  imap_host: "127.0.0.1"
  imap_port: %d
  smtp_host: "127.0.0.1"
  password_env: "KALICO_TEST_PASSWORD"
  password_command: ""
`, port)
	dir, path := secretProject(t, engine)

	for name, stdin := range map[string]string{
		"a wrong password": login("ana@souza.test", "wrong-password"),
		"a wrong address":  login("nobody@souza.test", testPassword),
	} {
		out, errOut, err := runInput(t, dir, stdin, "mail", "connect", "--json")
		if err == nil || !strings.Contains(err.Error(), "IMAP login failed") || out != "" {
			t.Errorf("%s: %v, printed %q", name, err, out)
		}
		if strings.Contains(errOut, "wrong-password") || strings.Contains(errOut, testPassword) {
			t.Errorf("%s: the error tells the password: %s", name, errOut)
		}
		if cvText(t, path) != engine || len(keychain.commands) > 0 {
			t.Errorf("%s: something was stored", name)
		}
	}

	out, errOut, err := runInput(t, dir, login(" ana@souza.test ", testPassword), "mail", "connect")
	if err != nil || !strings.Contains(out, "ana@souza.test") || strings.Contains(out+errOut, testPassword) {
		t.Fatalf("connect printed %q and %q, %v", out, errOut, err)
	}
	if got := keychain.get("job-engine-mail", "engine"); got != testPassword {
		t.Errorf("the Keychain has %q", got)
	}
	want := strings.NewReplacer("old@souza.test", "ana@souza.test", `password_command: ""`, `password_command: "`+readsThePassword+`"`).Replace(engine)
	if got := cvText(t, path); got != want {
		t.Errorf("engine.yaml:\n%s\nwant:\n%s", got, want)
	}
	if out, _, err := runInput(t, dir, "", "mail", "check"); err != nil || !strings.Contains(out, "ana@souza.test") {
		t.Errorf("mail check after connect = %q, %v", out, err)
	}
}

func TestMailConnectFindsTheServers(t *testing.T) {
	const kept = `mail:
  address: "engine@souza.test"
  username: "login-name"
  imap_host: "mx.souza.test"
  imap_port: 1993
  smtp_host: "mx.souza.test"
  smtp_port: 465
  password_command: "` + exampleOfTheItem + `"
`
	for name, c := range map[string]struct {
		engine, address string
		login           mail.Config
		file            string
	}{
		"the same address": {kept, "engine@souza.test",
			mail.Config{Username: "login-name", IMAPHost: "mx.souza.test", IMAPPort: 1993}, kept},
		"another address of the domain": {kept, "ana@Souza.test",
			mail.Config{Username: "ana@Souza.test", IMAPHost: "mx.souza.test", IMAPPort: 1993},
			strings.NewReplacer("engine@souza.test", "ana@Souza.test", "login-name", "").Replace(kept)},
		"a provider of the table": {kept, "a@icloud.com",
			mail.Config{Username: "a@icloud.com", IMAPHost: "imap.mail.me.com", IMAPPort: 993},
			strings.NewReplacer("engine@souza.test", "a@icloud.com", "login-name", "", `imap_host: "mx.souza.test"`, `imap_host: "imap.mail.me.com"`,
				`smtp_host: "mx.souza.test"`, `smtp_host: "smtp.mail.me.com"`, "1993", "993", "465", "587").Replace(kept)},
		"a domain of its own": {"", "ana@prado.test",
			mail.Config{Username: "ana@prado.test", IMAPHost: "imap.prado.test", IMAPPort: 993},
			`mail:
  address: "ana@prado.test"
  imap_host: "imap.prado.test"
  imap_port: 993
  smtp_host: "smtp.prado.test"
  smtp_port: 587` + passwordInTheFile},
	} {
		t.Run(name, func(t *testing.T) {
			newFakeKeychain(t)
			logins := recordLogins(t, nil)
			dir, path := secretProject(t, c.engine)
			if _, _, err := runInput(t, dir, login(c.address, testPassword), "mail", "connect", "--json"); err != nil {
				t.Fatal(err)
			}
			c.login.Address, c.login.Password = c.address, testPassword
			if len(*logins) != 1 || (*logins)[0] != c.login {
				t.Errorf("logged in with %+v, want %+v", *logins, c.login)
			}
			if got := cvText(t, path); got != c.file {
				t.Errorf("engine.yaml:\n%s\nwant:\n%s", got, c.file)
			}
		})
	}
}

func TestMailConnectWithANewPasswordRestartsTheAgents(t *testing.T) {
	oldSettle := settle
	defer func() { settle = oldSettle }()
	settle = 0
	keychain := newFakeKeychain(t)
	recordLogins(t, nil)
	keychain.put(t, "job-engine-mail", "engine", "revoked-password")
	const engine = "mail:\n  address: \"ana@prado.test\"\n  imap_host: \"imap.prado.test\"\n  smtp_host: \"smtp.prado.test\"\n  password_command: \"" + exampleOfTheItem + "\"\n"
	dir, path := secretProject(t, engine)
	hourAgo := time.Now().Add(-time.Hour)
	if err := os.Chtimes(path, hourAgo, hourAgo); err != nil {
		t.Fatal(err)
	}
	changed := watchFiles(path)
	if _, _, err := runInput(t, dir, login("ana@prado.test", testPassword), "mail", "connect"); err != nil {
		t.Fatal(err)
	}
	if keychain.get("job-engine-mail", "engine") != testPassword || cvText(t, path) != engine {
		t.Errorf("the new password was not stored alone:\n%s", cvText(t, path))
	}
	if !changed() {
		t.Error("the apply agent keeps the password it read when it started: engine.yaml has to look changed to restart it")
	}
}

func TestMailConnectRefusesABadLogin(t *testing.T) {
	keychain := newFakeKeychain(t)
	logins := recordLogins(t, nil)
	const engine = "mail: {}\n"
	dir, path := secretProject(t, engine)
	for name, c := range map[string]struct{ stdin, want string }{
		"nothing":                     {"", "stdin"},
		"not JSON":                    {"secret-word", "stdin"},
		"another key":                 {`{"address": "ana@prado.test", "senha": "secret-word"}`, "stdin"},
		"a password that is no text":  {`{"address": "ana@prado.test", "password": 12345678}`, "stdin"},
		"no address":                  {login("", "secret-word"), "address"},
		"no domain":                   {login("ana", "secret-word"), "address"},
		"a name with the address":     {login("Ana <ana@prado.test>", "secret-word"), "address"},
		"no password":                 {login("ana@prado.test", " "), "empty"},
		"a password on two lines":     {login("ana@prado.test", "secret-word\nx"), "line break"},
		"a password that is no ASCII": {login("ana@prado.test", "secret-wórd"), "ASCII"},
	} {
		out, errOut, err := runInput(t, dir, c.stdin, "mail", "connect", "--json")
		if err == nil || !strings.Contains(err.Error(), c.want) || out != "" {
			t.Errorf("%s: %v, printed %q", name, err, out)
		}
		if strings.Contains(errOut, "secret-w") || strings.Contains(errOut, "12345678") {
			t.Errorf("%s: the error tells the password: %s", name, errOut)
		}
	}
	if len(*logins) > 0 || len(keychain.commands) > 0 || cvText(t, path) != engine {
		t.Error("a refused login went further")
	}
}

func TestMailConnectChangesNothingWhenItCannotStore(t *testing.T) {
	recordLogins(t, nil)
	keychain := newFakeKeychain(t)
	keychain.fails = errors.New("locked: " + testPassword)
	const engine = "mail: {}\n"
	dir, path := secretProject(t, engine)
	_, errOut, err := runInput(t, dir, login("ana@prado.test", testPassword), "mail", "connect")
	if err == nil || !strings.Contains(errOut, "Keychain") || strings.Contains(errOut, testPassword) || cvText(t, path) != engine {
		t.Errorf("err %v, printed %q, engine.yaml:\n%s", err, errOut, cvText(t, path))
	}
	keychain.fails = nil
	writeFile(t, path, "mail: {adress: x}\n", 0o600)
	keychain.commands = nil
	if _, _, err := runInput(t, dir, login("ana@prado.test", testPassword), "mail", "connect"); err == nil || len(keychain.commands) > 0 {
		t.Errorf("with a broken engine.yaml: %v, and the Keychain got %d commands", err, len(keychain.commands))
	}
}

func TestMailConnectGivesBackTheOldPasswordWhenTheFileIsNotSaved(t *testing.T) {
	recordLogins(t, nil)
	keychain := newFakeKeychain(t)
	keychain.put(t, "job-engine-mail", "engine", "the old password")
	old := renameFile
	defer func() { renameFile = old }()
	renameFile = func(string, string) error { return errors.New("disk full") }
	dir, _ := secretProject(t, "mail: {address: \"ana@souza.test\"}\n")
	if _, errOut, err := runInput(t, dir, login("ana@prado.test", testPassword), "mail", "connect"); err == nil || !strings.Contains(errOut, "disk full") {
		t.Errorf("err %v, printed %q", err, errOut)
	}
	if got := keychain.get("job-engine-mail", "engine"); got != "the old password" {
		t.Errorf("the Keychain has %q", got)
	}
}

func TestMailConnectTakesAPasswordCopiedFromAWebPage(t *testing.T) {
	logins := recordLogins(t, nil)
	keychain := newFakeKeychain(t)
	dir, _ := secretProject(t, "mail: {}\n")
	copied := strings.ReplaceAll(testPassword, " ", "\u00a0") + "\u202f"
	if _, _, err := runInput(t, dir, login("ana@prado.test", copied), "mail", "connect"); err != nil {
		t.Fatal(err)
	}
	if got := keychain.get("job-engine-mail", "engine"); got != testPassword || len(*logins) != 1 || (*logins)[0].Password != testPassword {
		t.Errorf("stored %q and logged in with %+v, want plain spaces", got, *logins)
	}
}

func TestMailCheckTellsWhatIsWrong(t *testing.T) {
	port := imapServer(t, "ana@prado.test")
	mailbox := fmt.Sprintf("mail:\n  address: \"ana@prado.test\"\n  imap_host: \"127.0.0.1\"\n  imap_port: %d\n  smtp_host: \"127.0.0.1\"\n", port)
	t.Setenv("JOB_ENGINE_MAIL_PASSWORD", "")
	for name, c := range map[string]struct{ engine, want string }{
		"no mailbox":       {"", "not configured"},
		"the example":      {"mail: {address: engine@example.com, imap_host: a, smtp_host: b}\n", "not configured"},
		"no password":      {mailbox, "password"},
		"a failing store":  {mailbox + "  password_command: \"exit 44\"\n", "mail.password_command"},
		"a wrong password": {mailbox + "  password_command: \"echo wrong-password\"\n", "IMAP login failed"},
	} {
		dir, _ := secretProject(t, c.engine)
		out, errOut, err := runInput(t, dir, "", "mail", "check", "--json")
		if err == nil || !strings.Contains(err.Error(), c.want) || out != "" || strings.Contains(errOut, "wrong-password") {
			t.Errorf("%s: %v, printed %q and %q", name, err, out, errOut)
		}
	}
	dir := t.TempDir()
	writeFile(t, filepath.Join(dir, settingsFile), mailbox+"  password_command: \"echo "+testPassword+"\"\n", 0o600)
	if out, _, err := runInput(t, dir, "", "mail", "check"); err != nil || !strings.Contains(out, "ana@prado.test") {
		t.Errorf("mail check = %q, %v", out, err)
	}
}
