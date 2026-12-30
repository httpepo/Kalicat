package config

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"strings"

	"go.yaml.in/yaml/v3"
)

// MasterCV is the immutable single source of truth about the candidate.
type MasterCV struct {
	Personal       Personal     `yaml:"personal" json:"personal"`
	Summary        string       `yaml:"summary" json:"summary,omitempty"`
	Titles         []string     `yaml:"titles" json:"titles"` // title variants the resume may use
	Skills         []Skill      `yaml:"skills" json:"skills"`
	Experience     []Experience `yaml:"experience" json:"experience"`
	Education      []Education  `yaml:"education" json:"education"`
	Awards         []string     `yaml:"awards" json:"awards"`
	Volunteering   []Volunteer  `yaml:"volunteering" json:"volunteering"` // leadership and volunteer roles
	Languages      []Language   `yaml:"languages" json:"languages"`
	Certifications []string     `yaml:"certifications" json:"certifications"`
	Projects       []Project    `yaml:"projects" json:"projects"` // published apps and side projects
	// Version is the SHA-256 of the master_cv.yaml bytes this CV was loaded
	// from: a new version reevaluates the jobs rejected for missing skills.
	Version string `yaml:"-" json:"-"`
}

// Personal holds identity and contact data used on resumes and forms.
type Personal struct {
	FirstName string `yaml:"first_name" json:"first_name,omitempty"`
	LastName  string `yaml:"last_name" json:"last_name,omitempty"`
	Name      string `yaml:"name" json:"name,omitempty"`
	Headline  string `yaml:"headline" json:"headline,omitempty"`
	Email     string `yaml:"email" json:"email,omitempty"`
	Phone     string `yaml:"phone" json:"phone,omitempty"`
	Location  string `yaml:"location" json:"location,omitempty"`
	City      string `yaml:"city" json:"city,omitempty"`
	Region    string `yaml:"region" json:"region,omitempty"`
	Country   string `yaml:"country" json:"country,omitempty"`
	Links     Links  `yaml:"links" json:"links"`
	// YearsOfExperience answers "how many years of experience" questions.
	YearsOfExperience int `yaml:"years_of_experience" json:"years_of_experience,omitempty"`
	// CurrentCompany / CurrentTitle default to the first experience entry.
	CurrentCompany string `yaml:"current_company" json:"current_company,omitempty"`
	CurrentTitle   string `yaml:"current_title" json:"current_title,omitempty"`
}

// Links are rendered as plain text ("GitHub: ...") — never icons.
type Links struct {
	GitHub    string `yaml:"github" json:"github,omitempty"`
	LinkedIn  string `yaml:"linkedin" json:"linkedin,omitempty"`
	Portfolio string `yaml:"portfolio" json:"portfolio,omitempty"`
	Website   string `yaml:"website" json:"website,omitempty"`
}

// Skill is a canonical skill name plus synonyms ("SPM" for "Swift Package Manager").
type Skill struct {
	Name    string   `yaml:"name" json:"name"`
	Aliases []string `yaml:"aliases" json:"aliases"`
	Years   float64  `yaml:"years" json:"years,omitempty"`
}

// Experience is one position with its bullets.
type Experience struct {
	Company  string   `yaml:"company" json:"company"`
	Title    string   `yaml:"title" json:"title"`
	Location string   `yaml:"location" json:"location,omitempty"`
	Start    string   `yaml:"start" json:"start,omitempty"`
	End      string   `yaml:"end" json:"end,omitempty"`
	Bullets  []Bullet `yaml:"bullets" json:"bullets"`
}

// Bullet is an achievement line. In YAML it may be a plain string or a
// mapping {text, skills}. ID is assigned at load time ("e0b1") and is what the
// LLM refers to when selecting and rewording bullets; its text is checked
// against Text before it is used.
type Bullet struct {
	ID     string   `yaml:"-" json:"-"`
	Text   string   `yaml:"text" json:"text"`
	Skills []string `yaml:"skills" json:"skills"`
}

// UnmarshalYAML accepts both "- text" and "- {text: ..., skills: [...]}".
func (b *Bullet) UnmarshalYAML(n *yaml.Node) error {
	if n.Kind == yaml.ScalarNode {
		b.Text = n.Value
		return nil
	}
	type plain Bullet
	var p plain
	if err := n.Decode(&p); err != nil {
		return err
	}
	*b = Bullet(p)
	return nil
}

func (b *Bullet) UnmarshalJSON(data []byte) error {
	if json.Unmarshal(data, &b.Text) == nil {
		return nil
	}
	type plain Bullet
	dec := json.NewDecoder(bytes.NewReader(data))
	dec.DisallowUnknownFields()
	return dec.Decode((*plain)(b))
}

// Education is a degree.
type Education struct {
	Institution string `yaml:"institution" json:"institution"`
	Degree      string `yaml:"degree" json:"degree,omitempty"`
	Start       string `yaml:"start" json:"start,omitempty"`
	End         string `yaml:"end" json:"end,omitempty"`
}

// Volunteer is a leadership or volunteer role (student government,
// communities, teaching assistance), printed on one line as written.
type Volunteer struct {
	Role         string `yaml:"role" json:"role"`
	Organization string `yaml:"organization" json:"organization"`
	Start        string `yaml:"start" json:"start,omitempty"`
	End          string `yaml:"end" json:"end,omitempty"`
}

// Project is a published app or side project, printed with its store link
// and the one line written here.
type Project struct {
	Name      string   `yaml:"name" json:"name"`
	Role      string   `yaml:"role" json:"role,omitempty"` // "Developer", "Contributor"...
	Platforms []string `yaml:"platforms" json:"platforms"`
	URL       string   `yaml:"url" json:"url,omitempty"`
	Start     string   `yaml:"start" json:"start,omitempty"`
	End       string   `yaml:"end" json:"end,omitempty"`
	Summary   string   `yaml:"summary" json:"summary"`
	Skills    []string `yaml:"skills" json:"skills"`
}

// Language is a spoken language and level.
type Language struct {
	Name  string `yaml:"name" json:"name"`
	Level string `yaml:"level" json:"level,omitempty"`
}

func (l Language) Label() string {
	if strings.TrimSpace(l.Level) == "" {
		return l.Name
	}
	return l.Name + " (" + l.Level + ")"
}

// LoadMasterCV reads, completes and validates master_cv.yaml.
func LoadMasterCV(path string) (*MasterCV, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var cv MasterCV
	if err := decodeStrictData(path, data, &cv); err != nil {
		return nil, err
	}
	cv.Version = MasterCVVersion(data)
	cv.complete()
	return &cv, cv.validate()
}

func MasterCVVersion(data []byte) string {
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:])
}

func (cv *MasterCV) complete() {
	p := &cv.Personal
	if p.Name == "" {
		p.Name = strings.TrimSpace(p.FirstName + " " + p.LastName)
	}
	if f := strings.Fields(p.Name); p.FirstName == "" && len(f) > 0 {
		p.FirstName = f[0]
		if len(f) > 1 {
			p.LastName = strings.Join(f[1:], " ")
		}
	}
	if len(cv.Experience) > 0 {
		if p.CurrentCompany == "" {
			p.CurrentCompany = cv.Experience[0].Company
		}
		if p.CurrentTitle == "" {
			p.CurrentTitle = cv.Experience[0].Title
		}
	}
	if p.Headline == "" && p.CurrentTitle != "" {
		p.Headline = p.CurrentTitle
	}
	if len(cv.Titles) == 0 && p.Headline != "" {
		cv.Titles = []string{p.Headline}
	}
	for i := range cv.Experience {
		for j := range cv.Experience[i].Bullets {
			cv.Experience[i].Bullets[j].ID = fmt.Sprintf("e%db%d", i, j)
		}
	}
}

func (cv *MasterCV) validate() error {
	return (&validationErrors{file: MasterCVFile, msgs: cv.problems()}).err()
}

func (cv *MasterCV) problems() []string {
	v := &validationErrors{}
	p := cv.Personal
	if p.Name == "" || p.Name == "Your Name" {
		v.addf("personal.name (or first_name/last_name) must be filled in")
	}
	if p.Email == "" || !strings.Contains(p.Email, "@") || strings.HasSuffix(p.Email, "@example.com") {
		v.addf("personal.email must be a real address")
	}
	if len(cv.Skills) == 0 {
		v.addf("at least one skill is required")
	}
	seen := map[string]bool{}
	for i, s := range cv.Skills {
		key := strings.ToLower(strings.TrimSpace(s.Name))
		if key == "" {
			v.addf("skills[%d].name is empty", i)
		} else if seen[key] {
			v.addf("skill %q is listed twice", s.Name)
		}
		seen[key] = true
	}
	for i, p := range cv.Projects {
		if strings.TrimSpace(p.Name) == "" || strings.TrimSpace(p.Summary) == "" {
			v.addf("projects[%d] needs name and summary", i)
		}
		if p.URL != "" && !strings.HasPrefix(p.URL, "https://") {
			v.addf("projects[%d].url must start with https://", i)
		}
	}
	for i, e := range cv.Experience {
		if e.Company == "" || e.Title == "" {
			v.addf("experience[%d] needs company and title", i)
		}
		for j, b := range e.Bullets {
			if strings.TrimSpace(b.Text) == "" {
				v.addf("experience[%d].bullets[%d] is empty", i, j)
			}
			if hasPlaceholder(b.Text) {
				v.addf("experience[%d].bullets[%d] still has <placeholders>", i, j)
			}
		}
	}
	for i, a := range cv.Awards {
		if strings.TrimSpace(a) == "" {
			v.addf("awards[%d] is empty", i)
		} else if hasPlaceholder(a) {
			v.addf("awards[%d] still has <placeholders>", i)
		}
	}
	for i, r := range cv.Volunteering {
		if r.Role == "" || r.Organization == "" {
			v.addf("volunteering[%d] needs role and organization", i)
		} else if hasPlaceholder(r.Role + r.Organization) {
			v.addf("volunteering[%d] still has <placeholders>", i)
		}
	}
	return v.msgs
}

// hasPlaceholder reports template text such as "<feature>" left unfilled.
func hasPlaceholder(s string) bool { return strings.Contains(s, "<") && strings.Contains(s, ">") }

// SkillNames returns the canonical skill names in master CV order.
func (cv *MasterCV) SkillNames() []string {
	out := make([]string, len(cv.Skills))
	for i, s := range cv.Skills {
		out[i] = s.Name
	}
	return out
}

// Bullet looks a bullet up by ID.
func (cv *MasterCV) Bullet(id string) (Bullet, bool) {
	for _, e := range cv.Experience {
		for _, b := range e.Bullets {
			if b.ID == id {
				return b, true
			}
		}
	}
	return Bullet{}, false
}
