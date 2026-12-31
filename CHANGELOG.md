# Changelog

All notable changes to Kalicat are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and Kalicat follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.0.0] - 2026-12-31

The first version, with everything that Kalicat does today.

### Added

#### Finding jobs

- A search every hour in eight services where companies receive applications: Greenhouse, Lever, Ashby, Workable, SmartRecruiters, Recruitee, Personio and Teamtailor.
- The same search in eight job boards: Himalayas, RemoteOK, Jobicy, Arbeitnow, Working Nomads, We Work Remotely, Remotive and the Hacker News thread "Who is hiring?".
- New companies found without your help, through the Common Crawl index, the links in the postings and the names of the companies.
- The form of the company behind the "Apply" link of a job board, or the e-mail address when the posting asks for one.
- A limit for each site, a wait between searches, and a pause of hours after a site refuses.

#### Choosing them

- Your rules, checked when a job is found and again right before your resume goes out: how recent, on site or remote, where, in which languages, for which titles and terms, at which companies, with or without a visa, and for how much in each currency.
- One entry for each job, even when several sites list it.
- A comparison with your skills, your degrees and your certifications, which says what you have and what is missing.
- An AI model on your Mac that reads the best jobs and explains its decision. When only the place or the visa is in doubt, the job waits for you, unless your rules say to send it.
- A second chance for a job that was refused for a missing skill, when you add the skill to your resume.

#### Writing the resume

- A PDF for each job, made from your own resume: the title, a summary of two lines, the skills that the job asks for, your experience reworded for the job, and the projects closest to it.
- A check of each new line against your resume. A line that adds something is left out, and your own words take its place.
- A short letter signed with your contacts, in the e-mail, in the form or as a PDF.
- A Word copy for the forms that refuse PDF, when `pandoc` is installed.

#### Applying

- By e-mail, or in your Chrome on the forms of Greenhouse, Lever, Ashby, Workable, Recruitee, Personio and Teamtailor.
- Your saved answers in the forms, in English or in Portuguese, pay based on your minimum, and diversity questions declined when the form allows it. The AI model answers the required questions that are left, only when it is sure.
- The security codes of Greenhouse, read from the mailbox.
- Your pace: 20 applications a day, one every 20 to 40 minutes, and 120 days before the same company again. You can change all of them.
- A stop at a CAPTCHA, an account, a phone check, a video or a test. The job goes to your list, with the reason.
- After a failure, the resume and a picture of the form are kept, and you can send the job again. A site that fails three times in a row waits 24 hours.
- A rehearsal that fills the next form and sends nothing, with `job-engine apply --dry-run`.
- An e-mail to you after each application, with the resume that was sent, a summary of the job and of the company, the scores, and what your resume lacked. macOS shows a notification too.

#### Following the answers

- The confirmations and the answers of the companies, read from the mailbox of Kalicat. An interview, an offer or a refusal moves the card and sends you an alert.
- **Candidaturas**, a board with five columns: Enviado, Confirmado, Entrevista, Proposta and Encerrado. You can drag a card, write a note on it, and add an application that you made elsewhere.
- Applications without news for a month close by themselves, and open again when the company writes.

#### The app

- `Kalicat.app`, in Portuguese, with a dark theme in the yellow and orange of the cat's eye, and a light theme. Kalicat keeps working after you close it.
- A welcome in five steps, which can bring the data of another folder.
- **Vagas**, with the jobs that did not get your resume in five groups, the text of the posting, the reason in plain words, and actions for one job or for many.
- **Currículo**, your resume edited in the document itself, with its problems pointed out and an undo for what you remove.
- **Status**, with the switch, the pause, what needs your attention, the latest activity, and the day as a line.
- **Configurações**, with seven pages: the limits and the alerts, what to look for, the theme, the AI model, the accounts and permissions, accessibility, and updates.
- Text from 90% to 150%, more contrast, less motion, keyboard shortcuts, and a name for VoiceOver on every control.
- Edits that keep the comments of your files, and a history with the first version of each file and the last 19.
- Updates from the releases on GitHub, installed only when the same developer signed them.

#### The terminal

- `job-engine`, the same engine without the app. It has 21 commands, reports in JSON, and two macOS agents that keep it running. It runs on Linux too.

#### Your data

- The jobs and the history stay in a SQLite file on your Mac, the AI runs in oMLX, and the passwords stay in the Keychain. Kalicat has no account to create and uses no paid service.

#### The license

- The source code under the GNU General Public License v3.0. The app carries it, with the licenses of the libraries inside.

### Known gaps

- In four rare cases the same application can go out twice, and a form can get a wrong answer to some questions, such as the permit to work in the country of the job. [ARCHITECTURE.md](ARCHITECTURE.md#known-gaps) lists them. Check your saved answers before you turn Kalicat on.

## Before 1.0.0

There was no version before 1.0.0. Each section below is a day on which a part of it reached `main`.

### 2026-12-31

The new name and the new look.

#### Added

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

#### Changed

- Kalico is now Kalicat on every screen and in every message. The data folder, the bundle identifier, the
  LaunchAgents and the repository keep the old name, so nothing moves.
- The welcome has five steps: your resume, the model, the mailbox, what to look for, and the switch. Before, it
  only asked where your data was.
- You edit the resume in the document itself, not in a form.
- The app opens on **Vagas**.
- The rules are checked again right before sending, except for the age and the negative gate. Before, only
  `excluded_companies` was.
- Status says when the agents still run the engine of another app, such as `Kalico.app`.

#### Fixed

- A change in the settings no longer sends the next application at once. The daemon keeps the time of the next
  one across a restart.
- A posting that your rules had refused, and that the company then edited, comes back with its new text and is
  audited again. Before, it came back with the old text and the old verdict.
- `cv save` keeps the comments of an entry written in brackets.
- `onboard` and Status no longer ask for the data of the USCIS when a place only looks for a refusal
  (`visa_check_mode: jd_refusal`).

### 2026-12-30

The Mac app and new rules for jobs, in eleven pull requests.

#### Added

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

#### Fixed

- Letters are signed with your own contacts. The model used to make up an e-mail and a LinkedIn address
  ([#21](https://github.com/httpepo/kalico/pull/21)).
- Each sentence of the summary is checked against one fact of the resume, so two projects no longer mix in one
  sentence ([#23](https://github.com/httpepo/kalico/pull/23)).
- A language without a level and a course without a degree are printed without stray signs
  ([#19](https://github.com/httpepo/kalico/pull/19)).

### 2026-12-29

#### Added

- The resume rewords its bullets and its summary for each job. Code drops a text that adds something to
  `master_cv.yaml`.
- The pay range that Greenhouse publishes is read, so `salary_floor` applies to those jobs.

#### Changed

- The AI runs on oMLX with Gemma, no longer on Ollama. `engine.yaml` does not accept `embedding_model`,
  `num_ctx`, `keep_alive` or `memory_budget_gb` any more, and `onboard --pull-models` is gone.
- `salary_floor` is compared with the top of a posted range, not with its start.

#### Fixed

- Ordinary words are no longer read as skills. "Dental and vision insurance" counted as the Vision framework.

### 2026-11-30

#### Added

- `requeue <id>` also takes the jobs that wait for a review or for an answer
  ([#10](https://github.com/httpepo/kalico/pull/10)).
- An answer in `qa_memory.yaml` can belong to one company, with `companies`
  ([#10](https://github.com/httpepo/kalico/pull/10)).

#### Fixed

- No application goes out with a resume compiled from another `master_cv.yaml`
  ([#11](https://github.com/httpepo/kalico/pull/11)).

### 2026-11-29

#### Added

- Forms of Recruitee, Personio and Teamtailor, salaries read from postings, and checks for degrees and
  certifications.
- On-site rules for a whole country, and `geo_review.apply_languages`
  ([#2](https://github.com/httpepo/kalico/pull/2)).
- Diversity questions in Portuguese, and "how did you hear about us"
  ([#2](https://github.com/httpepo/kalico/pull/2)).
- `ignored_gaps`, the requirements that never count against you
  ([#4](https://github.com/httpepo/kalico/pull/4)).
- Cover letters as PDF, and salary answers from `salary_floor` ([#8](https://github.com/httpepo/kalico/pull/8)).

#### Changed

- Each ATS waits between runs, and a source that answers 429 is left alone for hours, also after a restart
  ([#2](https://github.com/httpepo/kalico/pull/2)).
- The e-mail about each application brings the resume that was sent, summaries, scores and warnings
  ([#7](https://github.com/httpepo/kalico/pull/7)).
- The resume lists exactly the skills that the job asks for and you have
  ([#8](https://github.com/httpepo/kalico/pull/8)).
- `make build` signs the engine, so macOS keeps its permissions from one build to the next
  ([#5](https://github.com/httpepo/kalico/pull/5)).

#### Fixed

- The security code of Greenhouse is read in Portuguese too, and a field that the page changed is typed again
  ([#3](https://github.com/httpepo/kalico/pull/3)).
- A Lever form that shows hCaptcha after the click is skipped, not left as unconfirmed
  ([#4](https://github.com/httpepo/kalico/pull/4)).
- Between two copies from the site of a company, the one that your rules accept is kept
  ([#8](https://github.com/httpepo/kalico/pull/8)).
- The questions of Workable show their text in the warnings, not a code
  ([#9](https://github.com/httpepo/kalico/pull/9)).

### 2026-11-28

#### Added

- The first engine: it collects jobs from ATS and job boards, ranks and audits them, writes a resume for each
  one, and applies on Greenhouse, Lever, Ashby and Workable. `cycle`, the apply daemon, `launchd` and `status`
  ([#1](https://github.com/httpepo/kalico/pull/1)).

#### Security

- The collector refuses links to addresses that are not public, redirects included.

[Unreleased]: https://github.com/httpepo/kalico/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/httpepo/kalico/releases/tag/v1.0.0
