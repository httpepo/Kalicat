package rules

import (
	"strings"
	"sync"

	"github.com/pemistahl/lingua-go"
)

const leastChance = 1e-5

// Lingua detects the language of job descriptions offline with lingua-go.
// Besides English and Portuguese it knows every other living language of the
// library, so a German or Ukrainian posting is recognized as such instead of
// being forced into en/pt. Models load lazily on first use.
type Lingua struct {
	once     sync.Once
	detector lingua.LanguageDetector
}

func (l *Lingua) init() {
	l.detector = lingua.NewLanguageDetectorBuilder().
		FromAllSpokenLanguages().
		WithLowAccuracyMode().
		Build()
}

// Detect returns the ISO 639-1 codes ("en", "pt", ...) of every language with
// a chance, the likeliest first, or none for a text without words.
func (l *Lingua) Detect(text string) []string {
	if strings.TrimSpace(text) == "" {
		return nil
	}
	l.once.Do(l.init)
	var langs []string
	for _, c := range l.detector.ComputeLanguageConfidenceValues(text) {
		if c.Value() >= leastChance {
			langs = append(langs, strings.ToLower(c.Language().IsoCode639_1().String()))
		}
	}
	return langs
}
