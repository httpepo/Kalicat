package cli

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const readsTheKey = "security find-generic-password -s job-engine-omlx -a omlx -w"

type fakeKeychain struct {
	folder   string
	commands []string
	fails    error
	forgets  bool
}

func newFakeKeychain(t *testing.T) *fakeKeychain {
	t.Helper()
	k := &fakeKeychain{folder: t.TempDir()}
	writeFile(t, filepath.Join(k.folder, "security"), `#!/bin/sh
[ "$1" = find-generic-password ] || exit 2
while [ $# -gt 0 ]; do
	case "$1" in
	-s) service="$2" ;;
	-a) account="$2" ;;
	esac
	shift
done
cd "`+k.folder+`"
item="$service-$account"
[ -n "$account" ] || item="$(ls | grep "^$service-" | head -1)"
[ -f "$item" ] || exit 44
cat "$item"
echo
`, 0o755)
	t.Setenv("PATH", k.folder+":/usr/bin:/bin")
	old := security
	t.Cleanup(func() { security = old })
	security = func(command string) error {
		k.commands = append(k.commands, command)
		if k.fails != nil || k.forgets {
			return k.fails
		}
		words := splitAsSecurity(command)
		item := map[string]string{}
		for i := 1; i+1 < len(words); i++ {
			if strings.HasPrefix(words[i], "-") && words[i] != "-U" {
				item[words[i]] = words[i+1]
				i++
			}
		}
		if words[0] != "add-generic-password" || item["-s"] == "" || item["-a"] == "" {
			t.Errorf("security got %q", command)
		}
		k.put(t, item["-s"], item["-a"], item["-w"])
		return nil
	}
	return k
}

func (k *fakeKeychain) put(t *testing.T, service, account, secret string) {
	t.Helper()
	writeFile(t, filepath.Join(k.folder, service+"-"+account), secret, 0o600)
}

func (k *fakeKeychain) get(service, account string) string {
	secret, _ := os.ReadFile(filepath.Join(k.folder, service+"-"+account))
	return string(secret)
}

func splitAsSecurity(line string) []string {
	var words []string
	var word strings.Builder
	inWord, quoted, escaped := false, false, false
	for _, c := range strings.TrimSuffix(line, "\n") {
		switch {
		case escaped:
			word.WriteRune(c)
			escaped = false
		case c == '\\':
			escaped, inWord = true, true
		case c == '"':
			quoted, inWord = !quoted, true
		case c == ' ' && !quoted:
			if inWord {
				words = append(words, word.String())
			}
			word.Reset()
			inWord = false
		default:
			word.WriteRune(c)
			inWord = true
		}
	}
	if inWord {
		words = append(words, word.String())
	}
	return words
}

func secretProject(t *testing.T, engine string) (dir, path string) {
	t.Helper()
	dir = t.TempDir()
	path = filepath.Join(dir, settingsFile)
	writeFile(t, path, engine, 0o600)
	return dir, path
}

func TestSecretSetStoresTheKeyAndReadsIt(t *testing.T) {
	const documented = "security find-generic-password -s job-engine-omlx -w"
	for name, c := range map[string]struct {
		command string
		others  map[string]string
		want    string
	}{
		"nothing configured":                       {"", nil, readsTheKey},
		"the command of the example":               {documented, nil, documented},
		"a command that reads something else":      {"echo other-key", nil, readsTheKey},
		"a command that fails":                     {"exit 44", nil, readsTheKey},
		"another item with the name comes first":   {documented, map[string]string{"another": "old-key"}, readsTheKey},
		"the full command, set by an earlier call": {readsTheKey, map[string]string{"another": "old-key"}, readsTheKey},
	} {
		t.Run(name, func(t *testing.T) {
			keychain := newFakeKeychain(t)
			for account, key := range c.others {
				keychain.put(t, "job-engine-omlx", account, key)
			}
			engine := "# Kept.\nllm:\n  api_key_command: \"" + c.command + "\"   # the key\n"
			dir, path := secretProject(t, engine)
			out, errOut, err := runInput(t, dir, testKey+"\n", "secret", "set", "omlx")
			if err != nil || out != "" || errOut != "" {
				t.Fatalf("printed %q and %q, %v; want nothing", out, errOut, err)
			}
			if got := keychain.get("job-engine-omlx", "omlx"); got != testKey {
				t.Errorf("the Keychain has %q", got)
			}
			if got := cvText(t, path); got != strings.Replace(engine, `"`+c.command+`"`, `"`+c.want+`"`, 1) {
				t.Errorf("engine.yaml:\n%s", got)
			}
			t.Setenv("OMLX_API_KEY", "")
			shown, _, err := runInput(t, dir, "", "settings", "show", "--json")
			if err != nil || !strings.Contains(shown, `"has_key": true`) || strings.Contains(shown, testKey) {
				t.Errorf("settings show after the key was stored: %v\n%s", err, shown)
			}
		})
	}
}

func TestSecretSetWorksWithoutAnEngineFile(t *testing.T) {
	keychain := newFakeKeychain(t)
	dir := t.TempDir()
	if err := os.Mkdir(filepath.Join(dir, "config"), 0o755); err != nil {
		t.Fatal(err)
	}
	if _, _, err := runInput(t, dir, testKey, "secret", "set", "omlx"); err != nil {
		t.Fatal(err)
	}
	if got := cvText(t, filepath.Join(dir, settingsFile)); got != "llm:\n  api_key_command: \""+readsTheKey+"\"\n" || keychain.get("job-engine-omlx", "omlx") != testKey {
		t.Errorf("engine.yaml = %q", got)
	}
}

func TestSecretSetQuotesTheKeyForSecurity(t *testing.T) {
	for _, key := range []string{`say "hi"`, `back\slash`, `end\`, `\"`, "it's", "$HOME `id` $(id)", "-w", "#a", "a  b", strings.Repeat(`"\`, 1000)} {
		keychain := newFakeKeychain(t)
		dir, _ := secretProject(t, "llm: {}\n")
		if _, _, err := runInput(t, dir, key, "secret", "set", "omlx"); err != nil {
			t.Errorf("%q: %v", key, err)
			continue
		}
		if got := keychain.get("job-engine-omlx", "omlx"); got != key {
			t.Errorf("%q was stored as %q", key, got)
		}
		if len(keychain.commands) != 1 || strings.Count(keychain.commands[0], "\n") != 1 || len(keychain.commands[0]) > 4096 {
			t.Errorf("%q: security got %q, want one line of up to 4096 bytes", key, keychain.commands)
		}
	}
}

func TestSecretSetRefusesAndTellsNothing(t *testing.T) {
	const engine = "llm:\n  api_key_command: \"\"\n"
	for name, c := range map[string]struct{ key, want string }{
		"empty":                       {"", "empty"},
		"only spaces":                 {" \n", "empty"},
		"two lines":                   {"first-half\nsecond-half", "line break"},
		"a carriage return inside":    {"first-half\rsecond-half", "line break"},
		"a letter the tool spells":    {"first-hálf", "ASCII"},
		"a tab the tool spells":       {"first-half\tsecond-half", "ASCII"},
		"longer than a security line": {strings.Repeat("first-half", 201), "2000"},
	} {
		keychain := newFakeKeychain(t)
		dir, path := secretProject(t, engine)
		out, errOut, err := runInput(t, dir, c.key, "secret", "set", "omlx")
		if err == nil || !strings.Contains(err.Error(), c.want) || out != "" {
			t.Errorf("%s: %v, printed %q", name, err, out)
		}
		if strings.Contains(errOut, "first-h") || strings.Contains(errOut, "second-half") {
			t.Errorf("%s: the error tells the key: %s", name, errOut)
		}
		if len(keychain.commands) > 0 || cvText(t, path) != engine {
			t.Errorf("%s: something was stored", name)
		}
	}
	for _, args := range [][]string{{"secret", "set"}, {"secret", "set", "mail"}, {"secret", "set", "omlx", testKey}} {
		if _, _, err := runInput(t, t.TempDir(), testKey, args...); err == nil {
			t.Errorf("%q did not fail", args)
		}
	}
}

var askOMLX = keyRefusal

func TestSecretSetKeepsTheKeyThatWorksWhenOMLXRefusesTheNewOne(t *testing.T) {
	old := keyRefusal
	defer func() { keyRefusal = old }()
	keyRefusal = askOMLX
	keychain := newFakeKeychain(t)
	keychain.put(t, "job-engine-omlx", "omlx", testKey)
	engine := "llm:\n  base_url: \"" + omlxServer(t, true).URL + "\"\n  api_key_command: \"" + readsTheKey + "\"\n"
	dir, path := secretProject(t, engine)
	_, errOut, err := runInput(t, dir, "pasted-by-mistake", "secret", "set", "omlx")
	if err == nil || !strings.Contains(errOut, "oMLX refused this key") || strings.Contains(errOut, "pasted-by-mistake") {
		t.Errorf("err %v, printed %q", err, errOut)
	}
	if got := keychain.get("job-engine-omlx", "omlx"); got != testKey || len(keychain.commands) > 0 || cvText(t, path) != engine {
		t.Errorf("the Keychain has %q after %d commands, engine.yaml:\n%s", got, len(keychain.commands), cvText(t, path))
	}
	if _, _, err := runInput(t, dir, testKey, "secret", "set", "omlx"); err != nil {
		t.Errorf("the key that works: %v", err)
	}
}

func TestSecretSetChecksThatTheKeychainGivesTheKeyBack(t *testing.T) {
	keychain := newFakeKeychain(t)
	keychain.forgets = true
	const engine = "llm:\n  api_key_command: \"echo other-key\"\n"
	dir, path := secretProject(t, engine)
	_, errOut, err := runInput(t, dir, testKey, "secret", "set", "omlx")
	if err == nil || !strings.Contains(errOut, "give it back") || strings.Contains(errOut, testKey) || cvText(t, path) != engine {
		t.Errorf("err %v, printed %q, engine.yaml:\n%s", err, errOut, cvText(t, path))
	}
}

func TestSecretSetChangesNothingWhenTheKeychainRefuses(t *testing.T) {
	keychain := newFakeKeychain(t)
	keychain.fails = errors.New(`the Keychain refused it: "` + testKey + `" is not allowed`)
	const engine = "llm:\n  api_key_command: \"\"\n"
	dir, path := secretProject(t, engine)
	out, errOut, err := runInput(t, dir, testKey, "secret", "set", "omlx")
	if err == nil || !strings.Contains(errOut, "the Keychain refused it") || strings.Contains(out+errOut, testKey) {
		t.Errorf("err %v, printed %q and %q", err, out, errOut)
	}
	if cvText(t, path) != engine {
		t.Error("engine.yaml changed although nothing was stored")
	}
}
