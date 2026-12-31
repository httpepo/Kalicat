package mail

import "testing"

func TestServersOfAnAddress(t *testing.T) {
	for domain, want := range map[string]Servers{
		"gmail.com":       {"imap.gmail.com", "smtp.gmail.com"},
		"googlemail.com":  {"imap.gmail.com", "smtp.gmail.com"},
		"GMail.com":       {"imap.gmail.com", "smtp.gmail.com"},
		"me.com":          {"imap.mail.me.com", "smtp.mail.me.com"},
		"hotmail.com":     {"outlook.office365.com", "smtp-mail.outlook.com"},
		"yahoo.com.br":    {"imap.mail.yahoo.com", "smtp.mail.yahoo.com"},
		"fastmail.fm":     {"imap.fastmail.com", "smtp.fastmail.com"},
		"zohomail.com":    {"imap.zoho.com", "smtp.zoho.com"},
		"souza.test":      {"imap.souza.test", "smtp.souza.test"},
		"mail.gmail.test": {"imap.mail.gmail.test", "smtp.mail.gmail.test"},
	} {
		if got := ServersOf(domain); got != want {
			t.Errorf("ServersOf(%q) = %+v, want %+v", domain, got, want)
		}
	}
}
