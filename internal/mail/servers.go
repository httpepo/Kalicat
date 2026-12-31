package mail

import (
	"slices"
	"strings"
)

const (
	IMAPPort = 993
	SMTPPort = 587
)

type Servers struct{ IMAP, SMTP string }

var providers = []struct {
	servers Servers
	domains []string
}{
	{Servers{"imap.gmail.com", "smtp.gmail.com"}, []string{"gmail.com", "googlemail.com"}},
	{Servers{"imap.mail.me.com", "smtp.mail.me.com"}, []string{"icloud.com", "me.com", "mac.com"}},
	{Servers{"outlook.office365.com", "smtp-mail.outlook.com"},
		[]string{"outlook.com", "outlook.com.br", "hotmail.com", "hotmail.com.br", "live.com", "msn.com"}},
	{Servers{"imap.mail.yahoo.com", "smtp.mail.yahoo.com"}, []string{"yahoo.com", "yahoo.com.br", "ymail.com", "rocketmail.com"}},
	{Servers{"imap.fastmail.com", "smtp.fastmail.com"}, []string{"fastmail.com", "fastmail.fm"}},
	{Servers{"imap.zoho.com", "smtp.zoho.com"}, []string{"zoho.com", "zohomail.com"}},
}

func ServersOf(domain string) Servers {
	domain = strings.ToLower(domain)
	for _, p := range providers {
		if slices.Contains(p.domains, domain) {
			return p.servers
		}
	}
	return Servers{"imap." + domain, "smtp." + domain}
}
