package textutil

import (
	"reflect"
	"strings"
	"testing"
)

func TestHTMLToText(t *testing.T) {
	in := `<h2>Requirements</h2><ul><li>5+ years of <b>Swift</b></li><li>SwiftUI &amp; UIKit</li></ul><script>x()</script><p>Remote&nbsp;OK</p>`
	want := "Requirements\n- 5+ years of Swift\n- SwiftUI & UIKit\nRemote OK"
	if got := HTMLToText(in); got != want {
		t.Errorf("HTMLToText = %q\nwant %q", got, want)
	}
	if got := UnescapedHTMLToText("&lt;p&gt;Hello &amp;amp; bye&lt;/p&gt;"); got != "Hello & bye" {
		t.Errorf("UnescapedHTMLToText = %q", got)
	}
}

func TestNormalizeAndPhrases(t *testing.T) {
	if got := Normalize("Node.js, CI/CD & C++ in São Paulo"); got != "node js ci cd c++ in sao paulo" {
		t.Errorf("Normalize = %q", got)
	}
	p := Padded("We use SwiftUI, Swift Concurrency (async/await) and Objective-C.")
	for _, phrase := range []string{"SwiftUI", "async/await", "objective-c", "Swift Concurrency"} {
		if !ContainsPhrase(p, phrase) {
			t.Errorf("missing %q", phrase)
		}
	}
	if ContainsPhrase(Padded("SwiftUI only"), "Swift") {
		t.Error("Swift must not match inside SwiftUI")
	}
}

func TestExtractEmails(t *testing.T) {
	text := `Apply at jobs.acme.com or email hiring@acme.io. Also: ana [at] startup [dot] dev,
	bob (at) corp.com and carl at acme dot org; noreply@acme.io is ignored.`
	got := ExtractEmails(text)
	want := []string{"hiring@acme.io", "ana@startup.dev", "bob@corp.com", "carl@acme.org"}
	if !reflect.DeepEqual(got, want) {
		t.Errorf("ExtractEmails = %v, want %v", got, want)
	}
}

func TestSplitSections(t *testing.T) {
	text := strings.Join([]string{
		"Acme builds banking apps.",
		"What you'll do:",
		"- Ship features in SwiftUI",
		"Requirements",
		"- 5+ years with Swift",
		"Nice to have",
		"- Kotlin",
		"About Acme",
		"We are 200 people.",
	}, "\n")
	s := SplitSections(text)
	kinds := []SectionKind{}
	for _, sec := range s {
		kinds = append(kinds, sec.Kind)
	}
	want := []SectionKind{SectionIntro, SectionResponsibilities, SectionRequirements, SectionNiceToHave, SectionCompany}
	if !reflect.DeepEqual(kinds, want) {
		t.Fatalf("kinds = %v, want %v", kinds, want)
	}
	if got := Collect(s, SectionRequirements); got != "- 5+ years with Swift" {
		t.Errorf("requirements = %q", got)
	}
	if ClassifyHeading("We are looking for someone who loves Swift and has shipped apps.") != "" {
		t.Error("a sentence is not a heading")
	}
	if ClassifyHeading("Preferred Qualifications:") != SectionNiceToHave {
		t.Error("preferred qualifications should be nice-to-have")
	}
}

func TestWordsAndTruncate(t *testing.T) {
	if got := Words("The iOS team and the Android team"); !reflect.DeepEqual(got, []string{"ios", "team", "android", "team"}) {
		t.Errorf("Words = %v", got)
	}
	if got := Truncate("abcdef", 3); got != "abc…" {
		t.Errorf("Truncate = %q", got)
	}
}

func TestApplicationEmail(t *testing.T) {
	cases := map[string]string{
		"Interested? Send your CV to jobs@acme.io and tell us about an app you shipped.": "jobs@acme.io",
		"Para se candidatar, envie seu currículo para vagas@empresa.com.br":              "vagas@empresa.com.br",
		"Candidaturas: rh@empresa.pt":                                                                        "rh@empresa.pt",
		"To apply, email hiring [at] tiny [dot] dev with your GitHub.":                                       "hiring@tiny.dev",
		"Questions about how we use your application data? Contact privacy@acme.com.":                        "",
		"If you need an accommodation during the application process, email accommodations@acme.com.":        "",
		"Our office: hello@acme.com\n\nWe build apps.":                                                       "",
		"We are a remote team.\n\nApply below.\n\nPress inquiries: press@acme.com":                           "",
		"Apply via our careers page. Report recruitment scams to fraud@acme.com":                             "",
		"Bewerbungen bitte an karriere@firma.de":                                                             "karriere@firma.de",
		"Apply at jobs.lever.co/acme — questions? reach out to Ana at ana@acme.io":                           "ana@acme.io",
		"Send a short note about yourself and your resume to careers@startup.co. We read every application.": "careers@startup.co",
	}
	for text, want := range cases {
		if got := ApplicationEmail(text); got != want {
			t.Errorf("ApplicationEmail(%q) = %q, want %q", text, got, want)
		}
	}
}

func TestParagraphs(t *testing.T) {
	for name, c := range map[string]struct{ html, plain, want string }{
		"paragraphs and entities": {"<p>One &amp; two.</p>\n<p>Three&nbsp;&mdash; four\n five.</p>", "", "One & two.\n\nThree — four five."},
		"a heading and a list": {"<h3>Requirements</h3><ul><li>5+ years of <b>Swift</b></li><li><p>SwiftUI</p></li>\n<li> </li></ul><p>Remote</p>", "",
			"Requirements\n\n- 5+ years of Swift\n- SwiftUI\n\nRemote"},
		"a list inside a list":     {"<ul><li>Apps<ul><li>iOS</li><li>macOS</li></ul></li><li>Tests</li></ul>", "", "- Apps\n- iOS\n- macOS\n- Tests"},
		"line breaks":              {"<div>Acme<br>Curitiba<br/><br/>We build apps.</div><div><br></div><div>Join us.</div>", "", "Acme\nCuritiba\n\nWe build apps.\n\nJoin us."},
		"tags inside tags":         {"<div><section><p>One.</p></section><div><p>Two.</p></div></div>", "", "One.\n\nTwo."},
		"escaped by the source":    {"&lt;p&gt;Hello &amp;amp; bye.&lt;/p&gt;&lt;ul&gt;&lt;li&gt;Swift&lt;/li&gt;&lt;/ul&gt;", "", "Hello & bye.\n\n- Swift"},
		"a sign that is not a tag": {"<p>Latency &lt; 100 ms, a&nbsp;<b>must</b>.</p>", "", "Latency < 100 ms, a must."},
		"code and invisible text":  {"<style>p{}</style><p>One.</p><p>\u200b&nbsp;</p><script>x()</script><!-- no --><p>\ufeffTwo.</p>", "", "One.\n\nTwo."},
		"bullets typed by hand":    {"<p>You know:</p><p>• Swift</p><p>· SwiftUI</p><p>Apply!</p>", "", "You know:\n\n- Swift\n- SwiftUI\n\nApply!"},
		"cells of a table":         {"<table><tr><td>Pay</td><td>$100k</td></tr><tr><td>Place</td><td>Remote</td></tr></table>", "", "Pay $100k\n\nPlace Remote"},
		"text and tags of HN":      {"Acme | iOS | REMOTE<p>We build apps.<p>Apply at <a href=\"https://acme.test\">acme.test</a>", "", "Acme | iOS | REMOTE\n\nWe build apps.\n\nApply at acme.test"},
		"plain text in the markup": {"We do R&D.\nLatency < 100 ms.\n\nJoin us &amp; grow.", "We do R&D. Latency", "We do R&D.\nLatency < 100 ms.\n\nJoin us & grow."},
		"plain text":               {"", "One.\r\nStill one.\n\n\n\nTwo.\n* Swift\n* Kotlin\nThree.", "One.\nStill one.\n\nTwo.\n\n- Swift\n- Kotlin\nThree."},
		"plain text on its lines":  {"", "One.\nTwo.\n- Swift\n- Kotlin\nThree.", "One.\n\nTwo.\n\n- Swift\n- Kotlin\n\nThree."},
		"tags without any text":    {"<div><br></div>", "One.", "One."},
		"nothing":                  {"", " \n ", ""},
	} {
		if got := Paragraphs(c.html, c.plain); got != c.want {
			t.Errorf("%s:\n%q\nwant\n%q", name, got, c.want)
		}
	}
}
