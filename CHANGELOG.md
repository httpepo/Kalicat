# Changelog

What changed in Kalicat, newest first. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

No version has been published yet. **Unreleased** holds what comes after the last dated section. Each dated
section is the day on which the changes reached `main`. When you tag a version, give Unreleased the number and
the date of that version.

## Unreleased

The app is now called Kalicat and has a new look.

### Added

- A dark theme with the yellow-to-orange light of the cat's eye, a light theme, a new icon and an opening.
- **Configurações**, with seven pages: Geral, Busca, Aparência, Modelo de IA, Acessos, Acessibilidade and
  Atualizações. A change to the engine goes to `engine.yaml` or `profile_rules.yaml` and keeps your comments.
- **Vagas** shows the posting next to the list, with why the job stopped, what your resume has for it and what
  is missing.
- **Mandar para a fila**, for an approved job that your rules took out of the queue.
- **Status** draws the day as a line, with each application, each search and the time of the next application.
- Text from 90% to 150%, more contrast, and less motion.
- The commands `settings`, `models`, `secret set omlx`, `mail check`, `mail connect`, `rules` and `jobs show`.
- `disabled: true` turns a place off in `profile_rules.yaml` and keeps its entry.
- `data/config_history/` keeps the first version of `engine.yaml` and `profile_rules.yaml`, and the last 19.
  `data/cv_history/` now keeps the first version of the resume too.
- `make dmg` also writes the Homebrew cask of the version. An app installed with Homebrew gives you the command
  that updates it.
- [ARCHITECTURE.md](ARCHITECTURE.md) and this changelog.

### Changed

- Kalico is now Kalicat on every screen and in every message. The data folder, the bundle identifier, the
  LaunchAgents and the repository keep the old name, so nothing moves.
- The welcome has five steps: your resume, the model, the mailbox, what to look for, and the switch. Before, it
  only asked where your data was.
- You edit the resume in the document itself, not in a form.
- The app opens on **Vagas**.
- The rules are checked again right before sending, except for the age and the negative gate. Before, only
  `excluded_companies` was.
- Status says when the agents still run the engine of another app, such as `Kalico.app`.

### Fixed

- A change in the settings no longer sends the next application at once. The daemon keeps the time of the next
  one across a restart.
- A posting that your rules had refused, and that the company then edited, comes back with its new text and is
  audited again. Before, it came back with the old text and the old verdict.
- `cv save` keeps the comments of an entry written in brackets.
- `onboard` and Status no longer ask for the data of the USCIS when a place only looks for a refusal
  (`visa_check_mode: jd_refusal`).

## 2026-12-30

The Mac app and new rules for jobs, in eleven pull requests.

### Added

- `Kalico.app`, with the engine inside, a Status screen and a switch for the agents. The commands `pause`,
  `resume` and `import`, and `--json` in `status` and `onboard`
  ([#14](https://github.com/httpepo/kalico/pull/14)).
- **Vagas**, the jobs found and not applied to, with the reason of each one, and the command `jobs`
  ([#15](https://github.com/httpepo/kalico/pull/15)).
- **Candidaturas**, a board of the applications sent, and the command `applications`
  ([#16](https://github.com/httpepo/kalico/pull/16)).
- The engine reads what companies answer, moves the card and sends an alert
  ([#17](https://github.com/httpepo/kalico/pull/17)).
- The app updates itself from GitHub releases, and `make dmg` packages a version
  ([#18](https://github.com/httpepo/kalico/pull/18)).
- **Currículo** edits `master_cv.yaml`, through the commands `cv show` and `cv save`
  ([#19](https://github.com/httpepo/kalico/pull/19)).
- `applications add` takes `--channel` and `--confirmed`, for what an earlier version sent
  ([#20](https://github.com/httpepo/kalico/pull/20)).
- An application without news for a month goes to Encerrado with the tag Expirou
  ([#22](https://github.com/httpepo/kalico/pull/22)).
- Three optional rules: `salary_floor.required: false`, `visa_check_mode: jd_refusal` and `excluded_companies`
  ([#23](https://github.com/httpepo/kalico/pull/23)).
- `salary_floor.required_for` keeps the floor only for the currencies you list
  ([#24](https://github.com/httpepo/kalico/pull/24)).

### Fixed

- Letters are signed with your own contacts. The model used to make up an e-mail and a LinkedIn address
  ([#21](https://github.com/httpepo/kalico/pull/21)).
- Each sentence of the summary is checked against one fact of the resume, so two projects no longer mix in one
  sentence ([#23](https://github.com/httpepo/kalico/pull/23)).
- A language without a level and a course without a degree are printed without stray signs
  ([#19](https://github.com/httpepo/kalico/pull/19)).

## 2026-12-29

### Added

- The resume rewords its bullets and its summary for each job. Code drops a text that adds something to
  `master_cv.yaml`.
- The pay range that Greenhouse publishes is read, so `salary_floor` applies to those jobs.

### Changed

- The AI runs on oMLX with Gemma, no longer on Ollama. `engine.yaml` does not accept `embedding_model`,
  `num_ctx`, `keep_alive` or `memory_budget_gb` any more, and `onboard --pull-models` is gone.
- `salary_floor` is compared with the top of a posted range, not with its start.

### Fixed

- Ordinary words are no longer read as skills. "Dental and vision insurance" counted as the Vision framework.

## 2026-11-30

### Added

- `requeue <id>` also takes the jobs that wait for a review or for an answer
  ([#10](https://github.com/httpepo/kalico/pull/10)).
- An answer in `qa_memory.yaml` can belong to one company, with `companies`
  ([#10](https://github.com/httpepo/kalico/pull/10)).

### Fixed

- No application goes out with a resume compiled from another `master_cv.yaml`
  ([#11](https://github.com/httpepo/kalico/pull/11)).

## 2026-11-29

### Added

- Forms of Recruitee, Personio and Teamtailor, salaries read from postings, and checks for degrees and
  certifications.
- On-site rules for a whole country, and `geo_review.apply_languages`
  ([#2](https://github.com/httpepo/kalico/pull/2)).
- Diversity questions in Portuguese, and "how did you hear about us"
  ([#2](https://github.com/httpepo/kalico/pull/2)).
- `ignored_gaps`, the requirements that never count against you
  ([#4](https://github.com/httpepo/kalico/pull/4)).
- Cover letters as PDF, and salary answers from `salary_floor` ([#8](https://github.com/httpepo/kalico/pull/8)).

### Changed

- Each ATS waits between runs, and a source that answers 429 is left alone for hours, also after a restart
  ([#2](https://github.com/httpepo/kalico/pull/2)).
- The e-mail about each application brings the resume that was sent, summaries, scores and warnings
  ([#7](https://github.com/httpepo/kalico/pull/7)).
- The resume lists exactly the skills that the job asks for and you have
  ([#8](https://github.com/httpepo/kalico/pull/8)).
- `make build` signs the engine, so macOS keeps its permissions from one build to the next
  ([#5](https://github.com/httpepo/kalico/pull/5)).

### Fixed

- The security code of Greenhouse is read in Portuguese too, and a field that the page changed is typed again
  ([#3](https://github.com/httpepo/kalico/pull/3)).
- A Lever form that shows hCaptcha after the click is skipped, not left as unconfirmed
  ([#4](https://github.com/httpepo/kalico/pull/4)).
- Between two copies from the site of a company, the one that your rules accept is kept
  ([#8](https://github.com/httpepo/kalico/pull/8)).
- The questions of Workable show their text in the warnings, not a code
  ([#9](https://github.com/httpepo/kalico/pull/9)).

## 2026-11-28

### Added

- The first engine: it collects jobs from ATS and job boards, ranks and audits them, writes a resume for each
  one, and applies on Greenhouse, Lever, Ashby and Workable. `cycle`, the apply daemon, `launchd` and `status`
  ([#1](https://github.com/httpepo/kalico/pull/1)).

### Security

- The collector refuses links to addresses that are not public, redirects included.
