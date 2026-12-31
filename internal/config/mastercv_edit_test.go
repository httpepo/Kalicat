package config

import (
	"encoding/json"
	"fmt"
	"math/rand/v2"
	"os"
	"reflect"
	"regexp"
	"slices"
	"strings"
	"testing"

	"go.yaml.in/yaml/v3"
)

func resume(t *testing.T) string {
	t.Helper()
	data, err := os.ReadFile("testdata/master_cv.yaml")
	if err != nil {
		t.Fatal(err)
	}
	return string(data)
}

func read(t *testing.T, source string) *MasterCV {
	t.Helper()
	cv, _, err := ReadMasterCV([]byte(source))
	if err != nil {
		t.Fatalf("%v:\n%s", err, source)
	}
	return cv
}

func asJSON(t *testing.T, cv *MasterCV) string {
	t.Helper()
	data, err := json.Marshal(cv)
	if err != nil {
		t.Fatal(err)
	}
	return strings.ReplaceAll(string(data), ":null", ":[]")
}

func edited(t *testing.T, source string, change func(*MasterCV)) string {
	t.Helper()
	cv := read(t, source)
	change(cv)
	asked := asJSON(t, cv)
	result, _, err := EditMasterCV([]byte(source), cv)
	if err != nil {
		t.Fatalf("%v, asked:\n%s", err, asked)
	}
	if got := asJSON(t, read(t, string(result))); got != asked {
		t.Fatalf("reads back as\n%s\nasked\n%s\nin\n%s", got, asked, result)
	}
	return string(result)
}

func changedLines(before, after string) (removed, added []string, both string) {
	a, b := strings.Split(before, "\n"), strings.Split(after, "\n")
	common := make([][]int, len(a)+1)
	for i := range common {
		common[i] = make([]int, len(b)+1)
	}
	for i := len(a) - 1; i >= 0; i-- {
		for j := len(b) - 1; j >= 0; j-- {
			common[i][j] = max(common[i+1][j], common[i][j+1])
			if a[i] == b[j] {
				common[i][j] = common[i+1][j+1] + 1
			}
		}
	}
	for i, j := 0, 0; i < len(a) || j < len(b); {
		switch {
		case i < len(a) && j < len(b) && a[i] == b[j]:
			i, j = i+1, j+1
		case j == len(b) || i < len(a) && common[i+1][j] >= common[i][j+1]:
			removed, both, i = append(removed, a[i]), both+"\n-"+a[i], i+1
		default:
			added, both, j = append(added, b[j]), both+"\n+"+b[j], j+1
		}
	}
	return removed, added, both
}

func remove[T any](list []T, at int) []T { return slices.Delete(slices.Clone(list), at, at+1) }

func insert[T any](list []T, at int, item T) []T { return slices.Insert(slices.Clone(list), at, item) }

func move[T any](list []T, from, to int) []T { return insert(remove(list, from), to, list[from]) }

func TestEditMasterCVChangesOnlyTheLinesOfTheEdit(t *testing.T) {
	for _, c := range []struct {
		name   string
		change func(*MasterCV)
		want   string
	}{
		{"nothing", func(cv *MasterCV) {}, ``},

		{"a value in double quotes", func(cv *MasterCV) { cv.Personal.Phone = "+55 11 91111-1111" }, `
-  phone: "+55 41 90000-0000"
+  phone: "+55 11 91111-1111"`},
		{"a value in single quotes", func(cv *MasterCV) { cv.Personal.Headline = "Ana's title" }, `
-  headline: 'Senior iOS Engineer'
+  headline: 'Ana''s title'`},
		{"a plain value with a comment", func(cv *MasterCV) { cv.Personal.Email = "ana.souza@souza.dev" }, `
-  email: ana@souza.dev          # the one the forms get
+  email: ana.souza@souza.dev          # the one the forms get`},
		{"numbers", func(cv *MasterCV) { cv.Personal.YearsOfExperience, cv.Skills[1].Years = 9, 3 }, `
-  years_of_experience: 8        # full years
+  years_of_experience: 9        # full years
-    years: 2.5
+    years: 3`},
		{"optional values cleared", func(cv *MasterCV) {
			cv.Personal.YearsOfExperience, cv.Personal.Links.Website, cv.Education[0].Start = 0, "", ""
		}, `
-  years_of_experience: 8        # full years
+  years_of_experience: 0        # full years
-    website: https://souza.dev/blog#top
+    website: ""
-    start: 2014
+    start: ""`},
		{"a field the file did not have", func(cv *MasterCV) {
			cv.Projects[1].Role, cv.Projects[1].End, cv.Skills[7].Years = "Contributor", "2022", 6
		}, `
+    years: 6
+    role: "Contributor"
+    end: "2022"`},
		{"the folded summary", func(cv *MasterCV) {
			cv.Summary = strings.Replace(cv.Summary, "Cares about", "Cares a lot about", 1)
		}, `
-  from a two-person startup to a bank with 4 million customers. Cares about
-  startup time, accessibility and small releases.
+  from a two-person startup to a bank with 4 million customers. Cares a lot
+  about startup time, accessibility and small releases.`},
		{"the summary cleared", func(cv *MasterCV) { cv.Summary = "" }, `
-summary: >-
-  iOS engineer with 8 years shipping Swift and SwiftUI apps to the App Store,
-  from a two-person startup to a bank with 4 million customers. Cares about
-  startup time, accessibility and small releases.
+summary: ""`},

		{"a skill added after the last one", func(cv *MasterCV) {
			cv.Skills = append(cv.Skills, Skill{Name: "GraphQL", Aliases: []string{"GQL"}, Years: 1.5})
		}, `
+  - name: "GraphQL"
+    aliases: ["GQL"]
+    years: 1.5`},
		{"a title added before the first one", func(cv *MasterCV) { cv.Titles = insert(cv.Titles, 0, "yes") }, `
+  - "yes"`},
		{"an item with nothing in it yet", func(cv *MasterCV) { cv.Languages = append(cv.Languages, Language{}) }, `
+  - {}`},
		{"a certification added in the middle", func(cv *MasterCV) {
			cv.Certifications = insert(cv.Certifications, 1, "Made up: the sequel")
		}, `
+- "Made up: the sequel"`},
		{"an experience added keeps the blank lines between them", func(cv *MasterCV) {
			cv.Experience = insert(cv.Experience, 0, Experience{Company: "Nova", Title: "Lead", Start: "2026",
				Bullets: []Bullet{{Text: "Started."}, {Text: "Hired two people.", Skills: []string{"Hiring"}}}})
		}, `
+  - company: "Nova"
+    title: "Lead"
+    start: "2026"
+    bullets:
+      - "Started."
+      - text: "Hired two people."
+        skills: ["Hiring"]
+`},

		{"an item removed goes with the comment above it", func(cv *MasterCV) { cv.Titles = remove(cv.Titles, 2) }, `
-  # (Mobile Engineer) only for teams that also ship Android
-  - Mobile Engineer (iOS)`},
		{"an experience removed goes with everything inside and one blank line", func(cv *MasterCV) {
			cv.Experience = remove(cv.Experience, 1)
		}, `
-  # (Lisbon) The bank. Names of internal systems stay out.
-  - company: 'Lumen Bank'
-    title: iOS Engineer
-    location: "Lisbon, Portugal"
-    start: "Mar 2019"
-    end: "Dec 2021"
-    bullets:
-      - "Shipped instant transfers to 4 million customers."   # (instant transfers) press release
-      - "Raised the unit test coverage of the payments module from 31% to 78%"
-
-      # (accessibility audit) external audit, May 2020
-      - text: 'Fixed the 42 findings of an accessibility audit in one quarter.'
-        skills: ["Accessibility"]
-`},
		{"commented-out bullets stay when a neighbor is removed", func(cv *MasterCV) {
			cv.Experience[0].Bullets = remove(cv.Experience[0].Bullets, 1)
		}, `
-      - "Led the move of 60 screens to SwiftUI: no release was late."`},
		{"the heading of a group stays when its first item is removed", func(cv *MasterCV) {
			cv.Skills = remove(cv.Skills, 2)
		}, `
-  - name: "SwiftUI"
-    aliases: ["Swift UI"]
-    years: 5`},
		{"the comment at the top of a list stays when the first item is removed", func(cv *MasterCV) {
			cv.Awards = remove(cv.Awards, 0)
		}, `
-  - "Hackathon winner, Invented City 2025"`},
		{"the last item removed", func(cv *MasterCV) { cv.Projects = remove(cv.Projects, 1) }, `
-
-  - name: "Pão de Queijo Timer"
-    platforms: [iOS]
-    url: https://apps.apple.com/app/id0000000002
-    start: "2021"
-    summary: "Oven timer with Live Activities."
-    skills:
-      - "ActivityKit"`},

		{"bullets reordered carry their comments", func(cv *MasterCV) {
			cv.Experience[0].Bullets = move(cv.Experience[0].Bullets, 2, 0)
		}, `
+      # (fleet map) the number is from the public report
+      - text: >-
+          Built the fleet map used by 1,200 operators, with offline tiles
+          and live positions over WebSocket.
+        skills:
+          - "UIKit"
+          - "Core Location"
-      # (fleet map) the number is from the public report
-      - text: >-
-          Built the fleet map used by 1,200 operators, with offline tiles
-          and live positions over WebSocket.
-        skills:
-          - "UIKit"
-          - "Core Location"`},
		{"an item edited and moved keeps its comments", func(cv *MasterCV) {
			cv.Skills[6].Years = 4
			cv.Skills = move(cv.Skills, 6, 0)
		}, `
+  # (SemVer) looks like numbers and must stay text
+  - name: "SemVer"
+    aliases: ["1.10", "2018-03-01", "yes"]    # (SemVer) quoted on purpose
+    years: 4
-  # (SemVer) looks like numbers and must stay text
-  - name: "SemVer"
-    aliases: ["1.10", "2018-03-01", "yes"]    # (SemVer) quoted on purpose`},
		{"two languages swapped", func(cv *MasterCV) { cv.Languages = move(cv.Languages, 1, 0) }, `
-  - name: "Portuguese"
-    level: "Native"
+  - name: "Portuguese"
+    level: "Native"`},

		{"a bullet with comments reworded", func(cv *MasterCV) {
			cv.Experience[0].Bullets[0].Text = "Cut the cold start to 0.9 s."
			cv.Experience[1].Bullets[0].Text = "Shipped instant transfers."
		}, `
-      - text: "Cut the cold start from 2.4 s to 0.9 s by moving 14 initializers off the main thread."
+      - text: "Cut the cold start to 0.9 s."
-      - "Shipped instant transfers to 4 million customers."   # (instant transfers) press release
+      - "Shipped instant transfers."   # (instant transfers) press release`},
		{"a plain bullet gets skills", func(cv *MasterCV) {
			cv.Experience[1].Bullets[0].Skills = []string{"Swift 6", "Payments"}
		}, `
-      - "Shipped instant transfers to 4 million customers."   # (instant transfers) press release
+      - text: "Shipped instant transfers to 4 million customers."   # (instant transfers) press release
+        skills: ["Swift 6", "Payments"]`},
		{"a folded bullet gets skills", func(cv *MasterCV) { cv.Experience[0].Bullets[3].Skills = []string{"Git"} }, `
-      - >-
-        Wrote the release checklist
-        that 5 teams adopted.
+      - text: >-
+          Wrote the release checklist
+          that 5 teams adopted.
+        skills: ["Git"]`},
		{"a bullet loses its skills", func(cv *MasterCV) { cv.Experience[0].Bullets[0].Skills = nil }, `
-      - text: "Cut the cold start from 2.4 s to 0.9 s by moving 14 initializers off the main thread."
-        skills: ["Swift 6", "Instruments"]
+      - "Cut the cold start from 2.4 s to 0.9 s by moving 14 initializers off the main thread."`},

		{"lists written in brackets", func(cv *MasterCV) {
			cv.Skills[0].Aliases = append(cv.Skills[0].Aliases, "Swift 5")
			cv.Skills[2].Aliases = nil
			cv.Skills[4].Aliases = []string{"FRP"}
			cv.Skills[6].Aliases = []string{"yes", "1.10"}
			cv.Projects[0].Platforms = remove(cv.Projects[0].Platforms, 0)
		}, `
-    aliases: ["Swift", "Apple Swift"]
+    aliases: ["Swift", "Apple Swift", "Swift 5"]
-    aliases: ["Swift UI"]
+    aliases: []
-  - {name: "Combine", aliases: [], years: 4}
+  - {name: "Combine", aliases: ["FRP"], years: 4}
-    aliases: ["1.10", "2018-03-01", "yes"]    # (SemVer) quoted on purpose
+    aliases: ["yes", "1.10"]    # (SemVer) quoted on purpose
-    platforms: ["iOS", "watchOS"]
+    platforms: ["watchOS"]`},
		{"a list emptied keeps the comments that are not of its items", func(cv *MasterCV) { cv.Titles = []string{} }, `
-titles:
-  - "Senior iOS Engineer"
-  - "iOS Engineer"
-  # (Mobile Engineer) only for teams that also ship Android
-  - Mobile Engineer (iOS)
+titles: []`},
		{"an empty list gets its first items", func(cv *MasterCV) {
			cv.Experience[2].Bullets = []Bullet{{Text: "Kept 3 apps alive."}, {Text: "Learned Swift.", Skills: []string{"Swift 6"}}}
		}, `
-    bullets: []
+    bullets:
+      - "Kept 3 apps alive."
+      - text: "Learned Swift."
+        skills: ["Swift 6"]`},
	} {
		t.Run(c.name, func(t *testing.T) {
			source := resume(t)
			if _, _, got := changedLines(source, edited(t, source, c.change)); got != c.want {
				t.Errorf("changed lines:%s\nwant:%s", got, c.want)
			}
		})
	}
}

func parts(v reflect.Value, wanted func(reflect.Value) bool) []reflect.Value {
	var found []reflect.Value
	if wanted(v) {
		found = append(found, v)
	}
	switch v.Kind() {
	case reflect.Struct:
		for f, field := range v.Fields() {
			if f.Tag.Get("json") != "-" {
				found = append(found, parts(field, wanted)...)
			}
		}
	case reflect.Slice:
		for i := range v.Len() {
			found = append(found, parts(v.Index(i), wanted)...)
		}
	}
	return found
}

func values(cv *MasterCV) []reflect.Value {
	return parts(reflect.ValueOf(cv).Elem(), func(v reflect.Value) bool {
		return v.Kind() != reflect.Struct && v.Kind() != reflect.Slice
	})
}

func lists(cv *MasterCV) []reflect.Value {
	return parts(reflect.ValueOf(cv).Elem(), func(v reflect.Value) bool { return v.Kind() == reflect.Slice })
}

var subjects = regexp.MustCompile(`\(([^)]+)\)`)

func lostComments(t *testing.T, comments, before, after string) []string {
	t.Helper()
	kept := asJSON(t, read(t, after))
	var lost []string
	for _, line := range strings.Split(comments, "\n") {
		at := strings.Index(line, "# ")
		if at < 0 || !strings.Contains(before, line[at:]) || strings.Contains(after, line[at:]) {
			continue
		}
		stays := true
		if about := subjects.FindStringSubmatch(line[at:]); about != nil {
			for _, subject := range strings.Split(about[1], ", ") {
				stays = stays && strings.Contains(kept, subject)
			}
		}
		if stays {
			lost = append(lost, line[at:])
		}
	}
	return lost
}

func TestEditMasterCVChangesOneLineForEachValue(t *testing.T) {
	source := resume(t)
	for i, old := range values(read(t, source)) {
		for _, clear := range []bool{false, true} {
			result := edited(t, source, func(cv *MasterCV) {
				switch v := values(cv)[i]; {
				case clear:
					v.SetZero()
				case v.Kind() == reflect.String:
					v.SetString("Edited " + v.String())
				case v.Kind() == reflect.Int:
					v.SetInt(v.Int() + 1)
				default:
					v.SetFloat(v.Float() + 0.5)
				}
			})
			removed, added, both := changedLines(source, result)
			onOneLine := old.Kind() != reflect.String || strings.Contains(source, old.String())
			if onOneLine && (len(removed) > 1 || len(added) > 1) {
				t.Errorf("value %d (%v), cleared %v, changed more than its line:%s", i, old, clear, both)
			}
			if lost := lostComments(t, source, source, result); len(lost) > 0 {
				t.Errorf("value %d (%v), cleared %v, lost %q", i, old, clear, lost)
			}
		}
	}
}

var section = regexp.MustCompile(`(?m)^\w+:`)

func sections(source string) map[string]string {
	starts := section.FindAllStringIndex(source, -1)
	texts := map[string]string{"": source[:starts[0][0]]}
	for i, at := range starts {
		end := len(source)
		if i+1 < len(starts) {
			end = starts[i+1][0]
		}
		texts[source[at[0]:at[1]]] = source[at[0]:end]
	}
	return texts
}

func TestEditMasterCVEveryKindOfEditOnEveryList(t *testing.T) {
	source := resume(t)
	without := func(list reflect.Value, at int) reflect.Value {
		rest := reflect.MakeSlice(list.Type(), 0, list.Len())
		return reflect.AppendSlice(reflect.AppendSlice(rest, list.Slice(0, at)), list.Slice(at+1, list.Len()))
	}
	with := func(list reflect.Value, at int, item reflect.Value) reflect.Value {
		longer := reflect.MakeSlice(list.Type(), 0, list.Len()+1)
		longer = reflect.Append(reflect.AppendSlice(longer, list.Slice(0, at)), item)
		return reflect.AppendSlice(longer, list.Slice(at, list.Len()))
	}
	added := func(list reflect.Value) reflect.Value {
		item := reflect.New(list.Type().Elem()).Elem()
		if item.Kind() == reflect.String {
			item.SetString("Added: 1.10")
			return item
		}
		for _, v := range parts(item, func(v reflect.Value) bool { return v.Kind() == reflect.String }) {
			v.SetString("Added # 2018")
		}
		return item
	}
	check := func(name string, list int, change func(reflect.Value)) {
		t.Helper()
		result := edited(t, source, func(cv *MasterCV) { change(lists(cv)[list]) })
		if lost := lostComments(t, source, source, result); len(lost) > 0 {
			t.Errorf("%s of list %d lost %q", name, list, lost)
		}
		before, after, different := sections(source), sections(result), 0
		for key, text := range before {
			if after[key] != text {
				different++
			}
		}
		if different > 1 || len(before) != len(after) {
			t.Errorf("%s of list %d changed %d sections", name, list, different)
		}
	}
	for i, list := range lists(read(t, source)) {
		last := list.Len() - 1
		for at := range list.Len() + 1 {
			check(fmt.Sprintf("adding item %d", at), i, func(v reflect.Value) { v.Set(with(v, at, added(v))) })
		}
		for at := range list.Len() {
			check(fmt.Sprintf("removing item %d", at), i, func(v reflect.Value) { v.Set(without(v, at)) })
		}
		for _, to := range [][2]int{{0, last}, {last, 0}, {0, 1}} {
			if last > 0 {
				check(fmt.Sprintf("moving item %d to %d", to[0], to[1]), i, func(v reflect.Value) {
					item := reflect.ValueOf(v.Index(to[0]).Interface())
					v.Set(with(without(v, to[0]), to[1], item))
				})
			}
		}
		check("emptying", i, func(v reflect.Value) { v.Set(reflect.MakeSlice(v.Type(), 0, 0)) })
	}
}

var places = map[string]func(*MasterCV, string){
	"a plain value":             func(cv *MasterCV, s string) { cv.Personal.LastName = s },
	"a value in double quotes":  func(cv *MasterCV, s string) { cv.Personal.FirstName = s },
	"a value in single quotes":  func(cv *MasterCV, s string) { cv.Personal.Headline = s },
	"a folded value":            func(cv *MasterCV, s string) { cv.Summary = s },
	"a folded bullet":           func(cv *MasterCV, s string) { cv.Experience[0].Bullets[3].Text = s },
	"a value YAML reads as int": func(cv *MasterCV, s string) { cv.Education[0].Start = s },
	"an item of a list":         func(cv *MasterCV, s string) { cv.Titles[2] = s },
	"an item in brackets":       func(cv *MasterCV, s string) { cv.Projects[1].Platforms[0] = s },
	"a value in braces":         func(cv *MasterCV, s string) { cv.Skills[4].Name = s },
	"a new field":               func(cv *MasterCV, s string) { cv.Projects[1].Role = s },
	"a new item":                func(cv *MasterCV, s string) { cv.Awards = append(cv.Awards, s) },
	"a new item in brackets":    func(cv *MasterCV, s string) { cv.Skills[6].Aliases = append(cv.Skills[6].Aliases, s) },
	"a bullet that gets skills": func(cv *MasterCV, s string) { cv.Experience[0].Bullets[3] = Bullet{Text: s, Skills: []string{s}} },
	"a bullet that loses them":  func(cv *MasterCV, s string) { cv.Experience[0].Bullets[2] = Bullet{Text: s} },
}

func TestEditMasterCVKeepsTextAsText(t *testing.T) {
	source := resume(t)
	for _, text := range []string{"2018", "1.10", "2018-03-01", "12:30", "0x1F", "1e3", "yes", "no", "on", "true", "null", "~"} {
		for place, set := range places {
			var doc yaml.Node
			if err := yaml.Unmarshal([]byte(edited(t, source, func(cv *MasterCV) { set(cv, text) })), &doc); err != nil {
				t.Fatal(err)
			}
			if quoted, plain := styles(&doc, text); quoted == 0 || plain > 0 {
				t.Errorf("%s: %s is written %d times as text and %d times without quotes", place, text, quoted, plain)
			}
		}
	}
}

func styles(n *yaml.Node, text string) (quoted, plain int) {
	if n.Kind == yaml.ScalarNode && n.Value == text {
		if n.Style == 0 {
			return 0, 1
		}
		return 1, 0
	}
	for _, child := range n.Content {
		q, p := styles(child, text)
		quoted, plain = quoted+q, plain+p
	}
	return quoted, plain
}

func TestEditMasterCVTakesAnyText(t *testing.T) {
	source := resume(t)
	for _, text := range []string{
		" leading", "trailing ", "double  space", "a: b", "a:", "- a", "a # b", "#a", "it's", `say "hi" \ bye`, "{a}", "[a]", "a, b",
		"*a", "&a", "!a", "%a", "@a", "`a", "|", ">", "?", "-", "---", "...", "<<", "tab\there", "ação 🌊 é", "no-break\u00a0space",
		"\ufeffmark", "bell\a", "line\u2028separator", "two\nlines", "two\n\nparagraphs\n", "\nfirst", "last\n\n", "a\n  b\n c",
		strings.Repeat("long words ", 40) + "end", strings.Repeat("x", 300),
	} {
		for place, set := range places {
			result := edited(t, source, func(cv *MasterCV) { set(cv, text) })
			if lost := lostComments(t, source, source, result); len(lost) > 0 {
				t.Errorf("%q as %s lost %q", text, place, lost)
			}
			if strings.ContainsRune(result, '\ufeff') {
				t.Errorf("%q as %s puts a byte order mark inside the file", text, place)
			}
		}
	}
}

func TestEditMasterCVBulletGetsAndLosesSkills(t *testing.T) {
	source := resume(t)
	for i, e := range read(t, source).Experience {
		for j, b := range e.Bullets {
			with := edited(t, source, func(cv *MasterCV) { cv.Experience[i].Bullets[j].Skills = []string{"Swift 6"} })
			back := edited(t, with, func(cv *MasterCV) { cv.Experience[i].Bullets[j].Skills = b.Skills })
			if len(b.Skills) == 0 && strings.Contains(source, b.Text) && back != source {
				_, _, both := changedLines(source, back)
				t.Errorf("experience %d, bullet %d did not come back as it was:%s", i, j, both)
			}
		}
	}
}

func TestEditMasterCVAddsMissingSections(t *testing.T) {
	const small = `# Small resume.
personal:
  name: Ana Souza
  # phone: "+55"

# What she knows.
skills:
  - name: Swift
    # years: 8
  # - name: Kotlin

# The end.
`
	got := edited(t, small, func(cv *MasterCV) {
		cv.Personal.Email, cv.Personal.Links.GitHub = "ana@souza.dev", "https://github.com/ana-souza-invented"
		cv.Summary, cv.Titles = "Builds apps.", []string{"iOS Engineer"}
		cv.Experience = []Experience{{Company: "Vela", Title: "Dev", Bullets: []Bullet{{Text: "Built it."}}}}
		cv.Education = []Education{{Institution: "Nowhere", End: "2018"}}
		cv.Awards, cv.Certifications = []string{"First"}, []string{"Made up"}
		cv.Volunteering = []Volunteer{{Role: "Organizer", Organization: "Meetup"}}
		cv.Languages = []Language{{Name: "Portuguese", Level: "Native"}}
		cv.Projects = []Project{{Name: "Tide", Platforms: []string{"iOS"}, Summary: "Tides."}}
	})
	const want = `# Small resume.
personal:
  name: Ana Souza
  email: "ana@souza.dev"
  links:
    github: "https://github.com/ana-souza-invented"
  # phone: "+55"

summary: "Builds apps."

titles:
  - "iOS Engineer"

# What she knows.
skills:
  - name: Swift
    # years: 8
  # - name: Kotlin

experience:
  - company: "Vela"
    title: "Dev"
    bullets:
      - "Built it."

education:
  - institution: "Nowhere"
    end: "2018"

awards:
  - "First"

volunteering:
  - role: "Organizer"
    organization: "Meetup"

languages:
  - name: "Portuguese"
    level: "Native"

certifications:
  - "Made up"

projects:
  - name: "Tide"
    platforms: ["iOS"]
    summary: "Tides."

# The end.
`
	if got != want {
		t.Errorf("got:\n%s\nwant:\n%s", got, want)
	}
	const bare = "personal:   # me\nskills:\nexperience: []\n"
	filled := edited(t, bare, func(cv *MasterCV) {
		cv.Personal.Name, cv.Personal.Links.GitHub = "Ana Souza", "https://github.com/ana-souza-invented"
		cv.Skills, cv.Experience = []Skill{{Name: "Swift", Years: 8}}, []Experience{{Company: "Vela", Title: "Dev"}}
	})
	if want := `personal:   # me
  name: "Ana Souza"
  links:
    github: "https://github.com/ana-souza-invented"
skills:
  - name: "Swift"
    years: 8
experience:
  - company: "Vela"
    title: "Dev"
`; filled != want {
		t.Errorf("sections without a value:\n%s\nwant:\n%s", filled, want)
	}
	for blank, gap := range map[string]string{"": "", "# Only a comment.\n": "\n", "---\n": "\n"} {
		if got := edited(t, blank, func(cv *MasterCV) { cv.Awards = []string{"First"} }); got != blank+gap+"awards:\n  - \"First\"\n" {
			t.Errorf("from %q: %q", blank, got)
		}
	}
}

func TestEditMasterCVKeepsOtherLayouts(t *testing.T) {
	const layouts = `personal: {name: Ana, email: "ana@souza.dev"}   # in braces
summary: |
  First line.
  Second line, # not a comment.
titles: ["One",   # about One
  'Two',          # about Two
  Three]          # about Three
awards:
certifications: []    # none yet
skills:
-   name: Swift       # wide dash
    aliases: !!seq [Swift 6]
-
    # own line
    name: UIKit
-   {years: 3, name: Combine}
experience:
- company: Vela
  title: iOS
    Engineer
  start: 2018
  bullets:
  - Plain text that
    goes on.          # about the plain one
  - {text: "Flow", skills: [Swift]}   # about the flow one
  - skills: [Swift]
    text: Skills first
  - text: "No skills"
    skills: []      # none
  -   text: "Spaced"

      # between
      skills:
      - Swift         # about Swift
`
	for _, c := range []struct {
		name   string
		change func(*MasterCV)
		want   string
	}{
		{"braces", func(cv *MasterCV) { cv.Personal.Name, cv.Personal.City = "Ana Souza", "Curitiba" }, `
-personal: {name: Ana, email: "ana@souza.dev"}   # in braces
+personal: {name: "Ana Souza", email: "ana@souza.dev", city: "Curitiba"}   # in braces`},
		{"literal text", func(cv *MasterCV) { cv.Summary = "First line.\nAnother.\n" }, `
-  Second line, # not a comment.
+  Another.`},
		{"brackets over many lines, first removed", func(cv *MasterCV) { cv.Titles = remove(cv.Titles, 0) }, `
-titles: ["One",   # about One
+titles: [   # about One`},
		{"brackets over many lines, last removed", func(cv *MasterCV) { cv.Titles = remove(cv.Titles, 2) }, `
-  Three]          # about Three
+  ]          # about Three`},
		{"brackets over many lines, reordered", func(cv *MasterCV) { cv.Titles = move(cv.Titles, 2, 0) }, `
-titles: ["One",   # about One
-  'Two',          # about Two
-  Three]          # about Three
+titles: [Three,   # about One
+  "One",          # about Two
+  'Two']          # about Three`},
		{"brackets over many lines, emptied", func(cv *MasterCV) { cv.Titles = []string{} }, `
-titles: ["One",   # about One
-  'Two',          # about Two
-  Three]          # about Three
+titles: [   # about One
+            # about Two
+  ]          # about Three`},
		{"no value yet", func(cv *MasterCV) { cv.Awards, cv.Certifications = []string{"First"}, []string{"Made up"} }, `
-certifications: []    # none yet
+  - "First"
+certifications:    # none yet
+  - "Made up"`},
		{"wide dashes", func(cv *MasterCV) { cv.Skills = move(cv.Skills, 1, 0); cv.Skills[0].Years = 2 }, `
--   name: Swift       # wide dash
-    aliases: !!seq [Swift 6]
+    years: 2
+-   name: Swift       # wide dash
+    aliases: !!seq [Swift 6]`},
		{"text over two lines", func(cv *MasterCV) {
			cv.Experience[0].Title, cv.Experience[0].Start = "iOS Developer", "2019"
			cv.Experience[0].Bullets[0].Skills = []string{"Swift"}
		}, `
-  title: iOS
-    Engineer
-  start: 2018
+  title: iOS Developer
+  start: "2019"
-  - Plain text that
-    goes on.          # about the plain one
+  - text: Plain text that
+      goes on.          # about the plain one
+    skills: ["Swift"]`},
		{"a bullet without skills keeps its form", func(cv *MasterCV) { cv.Experience[0].Bullets[3].Text = "Still none" }, `
-  - text: "No skills"
+  - text: "Still none"`},
		{"bullets in three forms lose their skills", func(cv *MasterCV) {
			for i := range cv.Experience[0].Bullets {
				cv.Experience[0].Bullets[i].Skills = nil
			}
		}, `
-  - {text: "Flow", skills: [Swift]}   # about the flow one
-  - skills: [Swift]
+  - "Flow"   # about the flow one
+  - skills: []
-  -   text: "Spaced"
+  -   "Spaced"
-      skills:
-      - Swift         # about Swift`},
	} {
		if _, _, got := changedLines(layouts, edited(t, layouts, c.change)); got != c.want {
			t.Errorf("%s changed lines:%s\nwant:%s", c.name, got, c.want)
		}
	}
}

func TestEditMasterCVFoldsAtTheWidthOfTheFile(t *testing.T) {
	const wide = `summary: >-
  This summary was folded by hand at a width of one hundred columns, which is more than the usual
  eighty, so that changing its last word must leave the first two lines exactly as they are in the
  file today.
`
	_, _, got := changedLines(wide, edited(t, wide, func(cv *MasterCV) { cv.Summary = strings.Replace(cv.Summary, "today", "now", 1) }))
	if want := "\n-  file today.\n+  file now."; got != want {
		t.Errorf("changed lines:%s\nwant:%s", got, want)
	}
}

func TestEditMasterCVKeepsCommentsInsideEmptiedBrackets(t *testing.T) {
	const full = "awards: [   # of the section\n  One,   # about One\n  Two\n]\n"
	emptied := edited(t, full, func(cv *MasterCV) { cv.Awards = []string{} })
	refilled := edited(t, emptied, func(cv *MasterCV) { cv.Awards = []string{"Three", "Four"} })
	if want := "awards: [\"Three\", \"Four\"   # of the section\n     # about One\n  \n]\n"; refilled != want {
		t.Errorf("emptied and filled again:\n%s\nwant:\n%s", refilled, want)
	}
}

func TestEditMasterCVKeepsCommentedOutItems(t *testing.T) {
	const awards = `awards:
  - One
  # - Old one,
  #   on two lines
  # about Two
  - Two
  - Three
  - Four
`
	for name, c := range map[string]struct {
		change func(*MasterCV)
		want   string
	}{
		"the item above removed": {func(cv *MasterCV) { cv.Awards = remove(cv.Awards, 0) }, `
-  - One`},
		"the item below removed": {func(cv *MasterCV) { cv.Awards = remove(cv.Awards, 1) }, `
-  # about Two
-  - Two`},
		"the item below moved": {func(cv *MasterCV) { cv.Awards = move(cv.Awards, 1, 3) }, `
-  # about Two
-  - Two
+  # about Two
+  - Two`},
		"all removed": {func(cv *MasterCV) { cv.Awards = []string{} }, `
-awards:
-  - One
+awards: []
-  # about Two
-  - Two
-  - Three
-  - Four`},
	} {
		if _, _, got := changedLines(awards, edited(t, awards, c.change)); got != c.want {
			t.Errorf("%s changed lines:%s\nwant:%s", name, got, c.want)
		}
	}
}

func TestEditMasterCVKeepsLineEndings(t *testing.T) {
	change := func(cv *MasterCV) {
		cv.Summary += " And tests."
		cv.Skills = append(move(cv.Skills, 5, 1), Skill{Name: "GraphQL", Years: 1})
		cv.Experience[0].Bullets[3].Skills = []string{"Git"}
		cv.Certifications = append(cv.Certifications, "Last one")
	}
	source := resume(t)
	want := edited(t, source, change)
	if got := edited(t, strings.ReplaceAll(source, "\n", "\r\n"), change); got != strings.ReplaceAll(want, "\n", "\r\n") {
		t.Error("the lines of a file with CRLF do not all end in CRLF")
	}
	unended := strings.TrimSuffix(source[:strings.Index(source, "# End of the file")], "\n")
	if got := edited(t, unended, change); !strings.HasSuffix(got, "\n- \"Last one\"") {
		t.Errorf("a file without a final line break ends in %q", got[len(got)-40:])
	}
}

func TestEditMasterCVRefuses(t *testing.T) {
	const source = `personal: {name: Ana, email: ana@souza.dev}
titles: {first: One}
awards:
  - First
  - Best app: 2025
skills:
  - name: Swift
    years: eight
`
	for name, c := range map[string]struct {
		change func(*MasterCV)
		want   string
	}{
		"a section left out":              {func(cv *MasterCV) { cv.Skills = nil }, "skills is missing"},
		"a list written as something":     {func(cv *MasterCV) { cv.Titles = []string{"Two"} }, "line 2 "},
		"emptying a list it cannot read":  {func(cv *MasterCV) { cv.Awards = []string{} }, "line 4 "},
		"the values it cannot read, left": {func(cv *MasterCV) { cv.Awards[0] = "Second" }, ""},
	} {
		cv := read(t, source)
		c.change(cv)
		result, problems, err := EditMasterCV([]byte(source), cv)
		if c.want == "" {
			if err != nil || len(problems) != 3 || !strings.Contains(string(result), "- Second\n  - Best app: 2025\n") {
				t.Errorf("%s: %v, problems %q in\n%s", name, err, problems, result)
			}
		} else if err == nil || !strings.Contains(err.Error(), c.want) {
			t.Errorf("%s: %v, want an error with %q", name, err, c.want)
		}
	}
	if _, _, err := EditMasterCV([]byte("personal: [\n"), &MasterCV{}); err == nil {
		t.Error("edited a file that is not YAML")
	}
	shared := "personal: {name: Ana, email: ana@souza.dev, city: &place Curitiba, region: *place}\nskills: [{name: Swift}]\n"
	moved := read(t, shared)
	moved.Personal.City = "Lisbon"
	if result, _, err := EditMasterCV([]byte(shared), moved); err == nil || !strings.Contains(err.Error(), "personal differs") {
		t.Errorf("an edit that also changes another value gave %v:\n%s", err, result)
	}
	fixed := read(t, source)
	fixed.Skills[0].Years = 8
	if result, _, err := EditMasterCV([]byte(source), fixed); err != nil || !strings.Contains(string(result), "\n    years: 8\n") {
		t.Errorf("a wrong value could not be fixed: %v\n%s", err, result)
	}
}

func TestReadMasterCVShowsAResumeWithProblems(t *testing.T) {
	cv, problems, err := ReadMasterCV([]byte("personal:\n  first_name: Ana\n  emial: ana@souza.dev\nskills:\n  - {name: Swift, years: eight}\n"))
	if err != nil {
		t.Fatal(err)
	}
	if got := asJSON(t, cv); !strings.Contains(got, `"personal":{"first_name":"Ana","links":{}}`) || !strings.Contains(got, `"skills":[{"name":"Swift","aliases":[]}]`) {
		t.Errorf("cv = %s, want it as written, without derived names", got)
	}
	all := strings.Join(problems, "\n")
	for _, want := range []string{"line 3: field emial not found", "line 5: cannot unmarshal", "personal.email must be a real address"} {
		if !strings.Contains(all, want) {
			t.Errorf("problems lack %q:\n%s", want, all)
		}
	}
	if cv, _, err := ReadMasterCV([]byte("personal: {name: ' '}\n")); err != nil || cv.Personal.Name != " " {
		t.Errorf("a blank name reads as %+v, %v", cv, err)
	}
	if _, problems, err := ReadMasterCV([]byte(resume(t))); err != nil || problems == nil || len(problems) > 0 {
		t.Errorf("the whole resume has problems %q, %v", problems, err)
	}
}

func TestMasterCVHasTheSameNamesInJSONAndYAML(t *testing.T) {
	var check func(reflect.Type)
	check = func(typ reflect.Type) {
		switch typ.Kind() {
		case reflect.Slice:
			check(typ.Elem())
		case reflect.Struct:
			for f := range typ.Fields() {
				if name, _, _ := strings.Cut(f.Tag.Get("json"), ","); name != f.Tag.Get("yaml") {
					t.Errorf("%s.%s is %q in JSON and %q in YAML", typ, f.Name, name, f.Tag.Get("yaml"))
				}
				check(f.Type)
			}
		}
	}
	check(reflect.TypeFor[MasterCV]())
	var bullets []Bullet
	if err := json.Unmarshal([]byte(`["Plain", {"text": "With skills", "skills": ["Swift"]}]`), &bullets); err != nil ||
		!reflect.DeepEqual(bullets, []Bullet{{Text: "Plain"}, {Text: "With skills", Skills: []string{"Swift"}}}) {
		t.Errorf("bullets = %+v, %v", bullets, err)
	}
	if err := json.Unmarshal([]byte(`[{"txet": "Typo"}]`), &bullets); err == nil {
		t.Error("a bullet with an unknown key was read")
	}
}

type editor struct{ *rand.Rand }

func (r editor) text() string {
	words := []string{"2018", "yes", "1.10", "", "a: b", "# c", "it's", `"q"`, "two\nlines", "ação 🌊", " x ", "-", "[d], {e}", "null",
		"some more words that make the line longer than the ones above"}
	return words[r.IntN(len(words))]
}

func (r editor) newValue(typ reflect.Type) reflect.Value {
	v := reflect.New(typ).Elem()
	r.fill(v)
	return v
}

func (r editor) fill(v reflect.Value) {
	switch v.Kind() {
	case reflect.String:
		v.SetString(r.text())
	case reflect.Int:
		v.SetInt(r.Int64N(30))
	case reflect.Float64:
		v.SetFloat(float64(r.IntN(30)) / 2)
	case reflect.Slice:
		for range r.IntN(3) {
			v.Set(reflect.Append(v, r.newValue(v.Type().Elem())))
		}
	case reflect.Struct:
		for f, field := range v.Fields() {
			if f.Tag.Get("json") != "-" && r.IntN(3) > 0 {
				r.fill(field)
			}
		}
	}
}

func (r editor) change(cv *MasterCV) {
	if all := values(cv); r.IntN(2) == 0 {
		switch v := all[r.IntN(len(all))]; {
		case v.Kind() != reflect.String || r.IntN(4) == 0:
			r.fill(v)
		case r.IntN(2) == 0:
			v.SetString(v.String() + " " + r.text())
		default:
			v.SetString(r.text() + " " + v.String())
		}
		return
	}
	all := lists(cv)
	list := all[r.IntN(len(all))]
	n := list.Len()
	changed := reflect.MakeSlice(list.Type(), 0, n+1)
	switch op := r.IntN(3); {
	case op == 0 || n == 0:
		at := r.IntN(n + 1)
		changed = reflect.Append(reflect.AppendSlice(changed, list.Slice(0, at)), r.newValue(list.Type().Elem()))
		changed = reflect.AppendSlice(changed, list.Slice(at, n))
	case op == 1:
		at := r.IntN(n)
		changed = reflect.AppendSlice(reflect.AppendSlice(changed, list.Slice(0, at)), list.Slice(at+1, n))
	default:
		for _, at := range r.Perm(n) {
			changed = reflect.Append(changed, list.Index(at))
		}
	}
	list.Set(changed)
}

func TestEditMasterCVRandomEdits(t *testing.T) {
	r := editor{rand.New(rand.NewPCG(2026, 12))}
	source := resume(t)
	current := source
	for i := range 400 {
		if i%8 == 0 {
			current = source
		}
		result := edited(t, current, func(cv *MasterCV) {
			for range 1 + r.IntN(3) {
				r.change(cv)
			}
		})
		if lost := lostComments(t, source, current, result); len(lost) > 0 {
			t.Fatalf("edit %d lost %q:\n%s", i, lost, result)
		}
		if again := edited(t, result, func(*MasterCV) {}); again != result {
			t.Fatalf("edit %d is not stable", i)
		}
		current = result
	}
}
