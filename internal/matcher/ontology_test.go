package matcher

import (
	"maps"
	"slices"
	"strings"
	"testing"

	"github.com/httpepo/kalico/internal/config"
)

func TestOrdinaryWordsAreNotSkills(t *testing.T) {
	ont := NewOntology(&config.MasterCV{Skills: []config.Skill{{Name: "Vision"}, {Name: "Accelerate", Aliases: []string{"vDSP"}},
		{Name: "Foundation"}, {Name: "Foundation Models"}, {Name: "Combine"}, {Name: "REST"}, {Name: "React"}, {Name: "Core ML"}}})
	cases := []struct{ text, want string }{
		{"We offer medical, dental, and vision insurance.", ""},
		{"Medical, Dental & Vision", ""},
		{"Strategic Vision: define and communicate the roadmap.", ""},
		{"Accelerate your career. You will accelerate new business opportunities.", ""},
		{"Staff iOS Engineer, Media Foundation", "iOS"},
		{"Combine strategic judgment with technical skill.", ""},
		{"You will work with the rest of the team.", ""},
		{"Swift is required. Combine what you know with what you learn.", "Swift"},
		{"SDKs for iOS, Android, and React Native", "Android, React Native, iOS"},
		{"Familiarity with reactive frameworks (RxSwift, Combine)", "Combine, RxSwift"},
		{"Face detection with Core ML and Vision", "Core ML, Vision"},
		{"SwiftUI and Foundation\nSignal processing in Swift with Accelerate", "Accelerate, Foundation, Swift, SwiftUI"},
		{"Audio analysis with vDSP", "Accelerate"},
		{"Design of REST and GraphQL APIs", "GraphQL, REST"},
		{"Web apps in React and TypeScript", "React, TypeScript"},
		{"On-device features with SwiftUI and Foundation Models", "Foundation Models, SwiftUI"},
	}
	for _, tc := range cases {
		if got := strings.Join(slices.Sorted(maps.Keys(ont.Set(tc.text))), ", "); got != tc.want {
			t.Errorf("%q names %q, want %q", tc.text, got, tc.want)
		}
	}
}
