package matcher

import (
	"slices"
	"strings"
	"testing"

	"github.com/httpepo/kalico/internal/config"
	"github.com/httpepo/kalico/internal/db"
	"github.com/httpepo/kalico/internal/job"
)

func TestTheCoverageReasonGivesItsMissingSkillsBack(t *testing.T) {
	var everySkill []string
	for _, entry := range vocabulary {
		name, _, _ := strings.Cut(strings.TrimLeft(entry, "=~"), "|")
		everySkill = append(everySkill, name)
	}
	for _, missing := range [][]string{nil, {"GraphQL"}, {"Fastlane", "GraphQL"}, everySkill} {
		if got := missingInReason(lowCoverageReason(0.6, 0.75, missing, 0.49)); !slices.Equal(got, missing) {
			t.Errorf("read %q back, want %q", got, missing)
		}
	}
	for _, reason := range []string{"", "negative gate: the title requires Flutter", "coverage of the basics (missing GraphQL); solid otherwise"} {
		if got := missingInReason(reason); got != nil {
			t.Errorf("%q gives %q, want nothing", reason, got)
		}
	}
}

func lowCoverage(missing ...string) db.Decision {
	return db.Decision{Status: job.StatusRejected, Reason: lowCoverageReason(0.6, 0.75, missing, 0.49)}
}

func gapPartial(auditJSON string) db.Decision {
	return db.Decision{Status: job.StatusGapPartial, Reason: "the resume lacks a must-have", AuditCategory: GapParcial, AuditJSON: auditJSON}
}

func TestMissingSkillsCountsTheJobsThatAskedForEach(t *testing.T) {
	cv := &config.MasterCV{Skills: []config.Skill{{Name: "Swift"}, {Name: "Bluetooth", Aliases: []string{"Core Bluetooth"}}},
		Experience: []config.Experience{{Bullets: []config.Bullet{{Text: "Moved the app to SwiftUI."}}}}}
	for _, c := range []struct {
		name      string
		decisions []db.Decision
		want      []MissingSkill
	}{
		{"none", nil, nil},
		{"one job is not enough", []db.Decision{lowCoverage("GraphQL")}, nil},
		{"most asked first, then by name",
			[]db.Decision{lowCoverage("Realm", "Fastlane", "GraphQL"), lowCoverage("Fastlane", "GraphQL", "Realm"), lowCoverage("GraphQL")},
			[]MissingSkill{{"GraphQL", 3}, {"Fastlane", 2}, {"Realm", 2}}},
		{"at most five",
			[]db.Decision{lowCoverage("Bazel", "Docker", "Fastlane", "GraphQL", "Python", "Realm"), lowCoverage("Bazel", "Docker", "Fastlane", "GraphQL", "Python", "Realm")},
			[]MissingSkill{{"Bazel", 2}, {"Docker", 2}, {"Fastlane", 2}, {"GraphQL", 2}, {"Python", 2}}},
		{"skills the resume has now",
			[]db.Decision{lowCoverage("Core Bluetooth", "GraphQL", "SwiftUI"), lowCoverage("Core Bluetooth", "GraphQL", "SwiftUI")},
			[]MissingSkill{{"GraphQL", 2}}},
		{"ignored gaps", []db.Decision{lowCoverage("GraphQL", "WebSockets"), lowCoverage("GraphQL", "WebSockets")}, []MissingSkill{{"GraphQL", 2}}},
		{"the audit of a partial gap",
			[]db.Decision{gapPartial(`{"missing_skills": ["Leadership"], "missing_requirements": ["GraphQL"]}`), lowCoverage("GraphQL"), gapPartial(""), gapPartial("{")},
			[]MissingSkill{{"GraphQL", 2}}},
		{"rejections that are not about coverage",
			[]db.Decision{lowCoverage("GraphQL"),
				{Status: job.StatusRejected, Reason: "negative gate: the title requires Flutter", AuditJSON: `{"missing_requirements": ["GraphQL"]}`},
				{Status: job.StatusRejected, Reason: lowCoverageReason(0.6, 0.75, []string{"GraphQL"}, 0.49), AuditCategory: Rejeitada}}, nil},
	} {
		if got := MissingSkills(c.decisions, cv, []string{"websocket"}); !slices.Equal(got, c.want) {
			t.Errorf("%s: %v, want %v", c.name, got, c.want)
		}
	}
}
