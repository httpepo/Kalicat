package applicator

import (
	"context"
	"encoding/json"
	"strings"
	"testing"

	"github.com/httpepo/kalico/internal/job"
	"github.com/httpepo/kalico/internal/matcher"
)

type letterLLM struct {
	body   string
	prompt string
}

func (l *letterLLM) TwoStep(_ context.Context, _, prompt string, _ json.RawMessage, out any) (string, error) {
	l.prompt = prompt
	*out.(*Letter) = Letter{Subject: "iOS Engineer", Body: l.body}
	return "", nil
}

func TestLettersAreSignedWithTheContactsOfTheCandidate(t *testing.T) {
	const signature = "Ana Souza\nana@souza.dev | https://www.linkedin.com/in/ana"
	const text = "Dear Beta team,\n\nI build iOS apps with Swift. My resume is attached.\n\nBest regards,\n"
	for name, c := range map[string]struct {
		body string
		kept bool
	}{
		"own contacts":            {text + signature, true},
		"spaces after the letter": {text + signature + " \n", true},
		"invented e-mail":         {text + "Ana Souza\nana.souza@example.com | https://www.linkedin.com/in/ana", false},
		"invented LinkedIn":       {text + "Ana Souza\nana@souza.dev | https://www.linkedin.com/in/ana-souza", false},
		"no contacts":             {text + "Ana Souza", false},
		"another e-mail before":   {"Write to me at ana@work.example.com.\n\n" + text + signature, false},
		"another link before":     {"See www.linkedin.com/in/ana-souza first.\n\n" + text + signature, false},
	} {
		t.Run(name, func(t *testing.T) {
			model := &letterLLM{body: c.body}
			w := &Writer{LLM: model, CV: testCV(), Ontology: matcher.NewOntology(testCV())}
			got := w.Write(t.Context(), &job.Job{Posting: job.Posting{Company: "Beta", Title: "iOS Engineer"}})
			if !strings.Contains(model.prompt, signature) {
				t.Errorf("the model was not told the contacts:\n%s", model.prompt)
			}
			if !strings.HasSuffix(got.Body, signature) || strings.Count(got.Body, "@") != 1 || strings.Count(got.Body, "linkedin") != 1 {
				t.Errorf("letter:\n%s\nwant it signed only with\n%s", got.Body, signature)
			}
			if kept := strings.HasPrefix(got.Body, text); kept != c.kept {
				t.Errorf("kept the letter of the model = %v, want %v:\n%s", kept, c.kept, got.Body)
			}
		})
	}
}

func TestLettersWithoutLinkedInAreSignedWithTheEmail(t *testing.T) {
	cv := testCV()
	cv.Personal.Links.LinkedIn = ""
	const signature = "Best regards,\nAna Souza\nana@souza.dev"
	for _, model := range []matcher.TwoStepLLM{nil, &letterLLM{body: "My resume is attached.\n\n" + signature}} {
		w := &Writer{LLM: model, CV: cv, Ontology: matcher.NewOntology(cv)}
		if got := w.Write(t.Context(), &job.Job{Posting: job.Posting{Company: "Beta", Title: "iOS Engineer"}}); !strings.HasSuffix(got.Body, signature) {
			t.Errorf("letter:\n%s\nwant it signed with\n%s", got.Body, signature)
		}
	}
}
