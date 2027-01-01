# Architecture

Kalicat finds jobs, sends a tailored resume to the ones that fit, and follows what the companies answer. This
page explains how the code does it, which rules it keeps, and why it is built this way. To install and use
Kalicat, read the [README](README.md). For what changed and when, read the [changelog](CHANGELOG.md).

## Two programs and one folder

Kalicat is two programs that work on the same folder.

- **The engine**, `job-engine`, is a command-line program in Go. It collects jobs, compares them with your
  resume, writes resumes, applies, and reads the answers. It works without the app.
- **The app**, `Kalicat.app`, is written in SwiftUI. It carries a copy of the engine and shows what the engine
  answers.

The folder has two parts. `config/` holds the four files that say who you are and what you want. `data/` holds
what the engine found and did. The app uses `~/Library/Application Support/Kalico`. In a terminal, the engine
uses the folder where you run it.

```text
Kalicat.app ── starts job-engine once for each read and each change ──┐
                                                                      ▼
                                                    config/   what you want
                                                    data/     what was found and sent
                                                                      ▲
launchd ────── keeps two agents running ──────────────────────────────┘
                 job-engine cycle
                 job-engine apply --daemon
```

| Process | When it runs | What it talks to |
| --- | --- | --- |
| `job-engine cycle` | While Kalicat is on, one round an hour | Job sites, the mailbox (IMAP and SMTP), oMLX |
| `job-engine apply --daemon` | While Kalicat is on, one application at a time | Application forms in Chrome, the mailbox (IMAP and SMTP), oMLX |
| Any other command | When the app or you start it, until it answers | What that command needs |

oMLX is the program that runs the AI model on your Mac. The mailbox is one that you create for the engine, not
your personal one.

## Rules the code keeps

Keep these rules when you change the code. Where a rule names a test, that test covers its main case.

1. **Only the engine reads and writes the data.** The app never reads the database or a file in `config/`. It
   looks at their size and date, and asks the engine again when they change (`FileStamp`, `FileWatcher`).
2. **The resume claims nothing that `master_cv.yaml` does not.** The AI chooses, orders and rewords. Code checks
   each new text, and drops it when it adds something (`TestRewordedBulletsStateOnlyWhatTheOriginalStates`). The
   title line is the exception, as step 4 says.
3. **An application that may have arrived waits for a person.** When no confirmation follows the click on the
   submit button, only `requeue <id>` sends the job again (`TestFailuresAfterTheSubmitClickAreUnconfirmed`).
   Some cases still escape this rule. They are in [Known gaps](#known-gaps).
4. **The engine passes no check made for people.** It solves no CAPTCHA, creates no account, and passes no
   identity or SMS check. It skips the job and says why (`TestCaptchaShownAfterSubmitSkipsTheJob`).
5. **Your rules are checked three times.** The engine checks them when it stores a job, each time it lists a job
   that waits (`TestJobsAndStatusFollowTheCurrentRules`), and right before it sends
   (`TestQueuedJobThatTheRulesNowTurnDownIsNeverSent`). Only the first time counts the age. The negative gate
   belongs to the match.
6. **Secrets stay in the Keychain or in the environment.** `engine.yaml` holds the command that reads a secret,
   never the secret. A command takes a secret on standard input, never as an argument
   (`TestSecretSetStoresTheKeyAndReadsIt`).
7. **The collector connects only to public addresses.** It checks the resolved address of every connection,
   redirects included, because the links come from strangers (`TestPageRefusesPrivateAddresses`).
8. **An edit keeps your comments.** A change made by the app or by a command rewrites only the lines of what
   changed, and is refused when the file would no longer load
   (`TestEditProfileRulesChangesOnlyTheLinesOfTheEdit`).

## The path of a job

A **posting** is what a site publishes. A **job** is a posting that the engine stored, with a status. An **ATS**
is the service where a company receives applications, such as Greenhouse or Lever.

```text
posting ─► rules ─► NEW ─► match ─► QUEUED ─► apply ─► SUBMITTED ─► CONFIRMED
             │               │                  │
             ▼               ▼                  ▼
       SKIPPED_RULES    DUPLICATE          SKIPPED_*   the form or the company stops it
                        REJECTED           FAILED      an error, and you can send it again
                        GAP_PARTIAL
                        REVIEW_GEO
                        SKIPPED_DOMAIN
```

### 1. Collect (`internal/collector`)

The engine reads public endpoints. It has no source for closed sites such as LinkedIn or Indeed.

- **Eight ATS**, one board per company: Greenhouse, Lever (US, then EU), Ashby, Workable, SmartRecruiters,
  Recruitee, Personio and Teamtailor.
- **Eight job boards**: Himalayas, RemoteOK, Jobicy, Arbeitnow, Working Nomads, We Work Remotely, Remotive, and
  the Hacker News thread "Who is hiring?".

Greenhouse is read in two steps, the list and then the details of the titles that matter. Himalayas is read
through its search, with one query for each term.

Requests run at the same time, with a limit for each host. Each ATS waits `min_interval_minutes` (25) between
runs, even when a restart starts a round early. A source that answers 429 and does not recover in the same run
is left alone for `sources.rate_limit_cooldown_minutes` (240), across restarts and forced runs. Himalayas and
Arbeitnow keep what they read before a 429, and that run counts as good. Remotive gets at most four calls a day.

The engine learns the boards of new companies in three ways:

- It searches the Common Crawl index every 7 days. A pattern that the index refuses does not stop the others.
- It registers the board of a company when a posting leads to its ATS form.
- It looks up the company of a relevant posting by name on four ATS APIs, for at most 10 companies in each run.
  A company without a board waits 30 days for the next look. The companies of Himalayas are never looked up.

You can also name a board yourself, in `sources.<ats>.slugs` of `engine.yaml`. The engine retires a board that
answers 404 three times in a row, unless you named it. It reads a quiet board once a day.

For a posting on a job board, the engine follows the "Apply" link to find the ATS form of the company. It does
not do this on Himalayas, whose pages answer with a challenge and whose terms ask to keep its own link. When a
posting asks for an e-mail instead, the engine takes the address.

### 2. Rules (`internal/rules`)

`profile_rules.yaml` decides what is worth a look, before any AI runs. A posting that names none of your
must-have terms is not stored. Any other is stored, and stays in `SKIPPED_RULES` unless all of these are true:

- **The title fits.** Optional rules, such as `title_reject_any`, keep out a "Senior Android Engineer" whose
  text only mentions iOS.
- **It is recent.** It was published today in your time zone, or within `max_age_hours`. When a source gives
  only a day, that day must be recent too, and the age counts from the first time the engine saw the posting.
- **The place fits.** On-site jobs need an allowed city or country. Remote jobs need an allowed region and
  language. The engine reads the language from the text, offline. A posting fails only when its text has almost
  no chance to be in an allowed language, so a few words pass. An entry can ask for proof that the company
  sponsors visas, from the USCIS table or from the text.
  With `visa_check_mode: jd_refusal`, only a posting that refuses sponsorship fails. An entry can also block
  terms such as "US Citizen Only". For on-site jobs, a text that offers sponsorship lifts the block.
- **The company is allowed.** `excluded_companies` matches whole words, so "Acme" also matches "Acme Payments"
  but not "Acmeware". Remote jobs in Brazil can be limited to a list of companies.
- **The pay reaches `salary_floor`.** The engine compares the top of the range for a year, in the currency of
  the posting. A month counts 12 times and an hour 2,080. A posting without a salary passes. With
  `required: false` the floor turns nothing down, except in the currencies of `required_for`.

A posting that names only a country, and does not say whether the job is remote, follows the remote rules of
that country. A posting that says only "Remote" passes when it is in English or Portuguese and has no blocked
term, and the auditor judges the place. A place with `disabled: true` accepts nothing, and its blocked terms
still count for those postings.

A posting that the rules refused is checked again, with the current rules, each time a source lists it.

A job that waits for you, for the match or for the daemon is checked again each time `jobs` lists it. While the
current rules refuse it, `jobs` shows it as `SKIPPED_RULES`, and `status` leaves it out of the queue and of the
review. The database keeps the status where it stopped, so the job goes back to its place when the rules accept
it again. A queued job that the daemon reaches in the meantime turns `SKIPPED_RULES` in the database too, and
then only `requeue` brings it back.

### 3. Match (`internal/matcher`)

The match goes from the cheapest check to the most expensive one, so the AI reads few jobs.

1. **Duplicates.** MinHash with LSH finds copies of one job, which share 80% of their text or have the same
   company and title. One copy stays and the others become `DUPLICATE`. The first of these wins: a copy that is
   queued or sent, one from the ATS of the company, one that the rules accept, one that is still `NEW`, one with
   a way to apply, and then the newest. A copy that the rules refused keeps its own status.
2. **Hard limits.** A job older than `application.max_age_hours` (24) leaves as `SKIPPED_RULES`, unless it came
   back from a failure, a rejection or a review. A job is `REJECTED` when one of these is true:
   - Its title or its requirements name something in the negative gate that you do not have.
   - It asks for a degree above yours and does not accept an equivalent. A resume without a degree is not
     rejected for this.
   - It asks for a certification that you do not have.
   - You cover less than 75% of the must-have skills. What you list in `ignored_gaps` does not count here, but
     the other three limits still see it.
3. **A way to apply.** A job with no e-mail and no known form becomes `SKIPPED_DOMAIN` here, before the AI
   spends time on it.
4. **Ranking.** BM25F weighs the title 4, the requirements 2 and the company 0.3. Reciprocal rank fusion (k =
   60) turns the ranks into a score. A posting under 4 hours old counts 1.25 times, and so does one that reaches
   an optional salary floor. The Tversky index (α 0.1, β 0.9) goes into the reason of a rejection, and can have
   a minimum too.
5. **Reading.** An optional cross-encoder (`llm.reranker_url`) orders the first 60 again. The auditor then reads
   up to 35, in that order or in the order of the score, and stops when the queue holds enough for the day. The
   jobs that it did not reach stay `NEW`.

The auditor asks the model twice: once to reason in plain text, and once at temperature 0 to turn that text into
JSON. It is told to ignore `ignored_gaps`. Code then corrects the answer:

- An approval becomes `GAP_PARCIAL` when it cites a technology that is not in `master_cv.yaml`, or when its
  confidence is under 0.80.
- An approval with a doubt about the place becomes `REVISAO_MANUAL_GEO`. So does a rejection that is only about
  the place or the visa.

| The auditor says | The job becomes |
| --- | --- |
| `ALTA_ADERENCIA` | `QUEUED`, with its resume compiled |
| `REVISAO_MANUAL_GEO` | `REVIEW_GEO`, or `QUEUED` when the language is in `geo_review.apply_languages` |
| `GAP_PARCIAL` | `GAP_PARTIAL` |
| `REJEITADA` | `REJECTED` |

### 4. Resume (`internal/resume`)

Each queued job gets its own PDF.

- **Title.** One from your list. For a job that involves iOS, it can be the title of the job itself, when every
  word comes from there. This is the only line that can say more than `master_cv.yaml`.
- **Summary.** Two lines. Each sentence rewords one fact of the resume, and claims only what that fact says. It
  can name only the technologies of the position or the project that the fact belongs to. A sentence taken from
  your own summary can use the whole resume.
- **Skills.** The ones the job asks for and you have, in the words of the job.
- **Experience.** At most four bullets for each position, reworded for the job.
- **Projects.** The `resume.max_projects` that are closest to what the team builds.

A new text is dropped when it adds a technology, a number, a business domain, a role, the name of the hiring
company or of another company or project of yours, or a denial such as "no third-party dependencies". The model
then compares each text with its original and drops any purpose, result or quality that the original does not
state. A dropped bullet is printed as you wrote it. When too few sentences pass, the summary of `master_cv.yaml`
is printed.

`typst` compiles the PDF from `config/templates/ats_resume.typ`, in one column. `pdftotext` proves that the text
can be read back, and the file must stay under 2.5 MB. What the resume lacks, and each correction, goes to you
in the e-mail about the application.

### 5. Apply (`internal/applicator`)

The daemon takes one job at a time: first the postings under 4 hours old, then the best score.

1. **Checks before the browser.** The rules again, the channel, the age, the company cooldown (120 days), and
   the resume. A resume compiled from another `master_cv.yaml` is compiled again first. When that fails, the job
   stays in the queue. Greenhouse publishes the questions of its US boards, so those are counted here too.
2. **Channel.** A direct e-mail with a short letter and the PDF, when the posting has an address. Otherwise a
   form on one of seven ATS: Greenhouse, Lever, Ashby, Workable, Recruitee, Personio and Teamtailor.
   SmartRecruiters is only read, because its form has several pages. `job.BlockedHosts` lists sites where the
   engine does not apply, such as Workday, LinkedIn and Gupy.
3. **Checks on the page.** A CAPTCHA on screen, a login, a phone check, a video or a test, and more than two
   required free-text questions stop the attempt with a `SKIPPED_*` status.
4. **Filling.** `go-rod` drives Chrome with its `stealth` page, which hides the usual signs of automation.
   Fields are found by their labels and typed at 45 to 110 ms a key. A field that the page changed meanwhile is
   typed again, because Lever fills some fields from the resume. Hidden text fields are never touched, because
   they are traps for robots. When a form refuses PDF, `pandoc` makes a Word copy.
5. **After the click.** The engine waits up to 30 seconds for the confirmation. When the page shows errors, it
   fills the form once more. It reads the security code of Greenhouse from the mailbox, every 5 seconds for up
   to 2 minutes.

| What a field asks | Where the answer comes from |
| --- | --- |
| Name, contacts, links, place, school | `master_cv.yaml`. In a list, `qa_memory.yaml` goes first |
| Years of experience | `qa_memory.yaml`, then `master_cv.yaml` |
| Pay | Only `salary_floor` |
| Gender, race, disability and the like | The option to decline |
| How you heard about the company, in a list | The site of the company, then Other, then any option but a referral |
| A box to agree or to consent | Yes, when it is required |
| A cover letter | A letter written for the job, signed with your contacts |
| Anything else | `qa_memory.yaml`, copied word for word |
| A required field that is still empty | The local model |

- **The pay** is the greater of the floor and the start of the posted range, in the currency and the period of
  the question. An answer below the floor, from any source, skips the job. An optional floor gives way to the
  top of a lower posted range, or to the highest option offered.
- **The local model** sees the field through the accessibility tree of Chrome, with your resume and your saved
  answers. It also chooses when a saved answer fits none of the options, and it gets a required diversity
  question that has no option to decline. Its answer counts only with a confidence of 0.80 or more. Without it,
  the job becomes `SKIPPED_LOW_CONFIDENCE`.

Three failures in a row on one ATS pause that ATS for 24 hours. The next attempt then decides whether it stays
open. The failure of a job that you sent again does not count. The daily limit counts only what the engine sent,
not what you sent by hand.

### 6. Follow the answers

- **Confirmations.** The daemon reads the mailbox each time it looks for the next job. A "thank you for
  applying" turns an application of the last 7 days into `CONFIRMED`.
- **Answers.** After each match, the cycle reads the new messages, 30 days back the first time. A message
  belongs to the latest application, of the last 180 days, to the company it names first. The model answers with
  one word: interview, offer, rejection or other. A question of a recruiter counts as an interview. The text of
  the message is not stored, and nothing is marked as read.

The column of a card on the board is computed when the board is read (`job.ColumnOf`). A column that you chose
wins, then the latest answer, then the confirmation. After a month without news the card shows in Encerrado.

### What each status means

| Status | Why the job is there | What takes it out |
| --- | --- | --- |
| `NEW` | The rules accept it. It waits for the match. | A match with room for it |
| `QUEUED` | It is approved and has a resume. | The daemon |
| `SUBMITTED` | The resume was sent. | The e-mail of the company |
| `CONFIRMED` | The company confirmed that it arrived. | Nothing |
| `FAILED` | The attempt ended in an error. | `requeue`, or a new build |
| `SKIPPED_RULES` | Your rules refuse it, or it got too old. | A source that lists it again when the rules accept it. `requeue`, if it had been approved. Nothing, if it got too old |
| `DUPLICATE` | It is a copy of another job. | Nothing, unless you remove the card that it was joined to |
| `REJECTED` | Your resume does not fit. | A new `master_cv.yaml`, or `requeue` |
| `GAP_PARTIAL` | Something is missing, or the auditor is not sure. You decide. | `requeue` |
| `REVIEW_GEO` | The place or the visa is in doubt. You decide. | `requeue` |
| `SKIPPED_TEXTAREAS` | The form has too many open questions. | Answers in `qa_memory.yaml`, then `requeue` |
| `SKIPPED_LOW_CONFIDENCE` | A question has no sure answer. | The same |
| `SKIPPED_DOMAIN` | There is no e-mail and no known form. | You, by hand |
| `SKIPPED_CAPTCHA`, `SKIPPED_LOGIN`, `SKIPPED_MEDIA` | The site wants a person. | You, by hand |
| `SKIPPED_FORMAT` | The form wants a file that the engine cannot send. | You, by hand |
| `SKIPPED_COOLDOWN` | You applied to this company not long ago. | Nothing |
| `SKIPPED_CLOSED` | The posting closed. | Nothing |

`mark-applied` turns any job that you applied to by hand into `SUBMITTED`.

### How a job comes back

- **A failure is kept with its resume.** Each failed attempt copies the resume that it used to
  `data/resumes/failed/<job>/`.
- **`requeue <id>` checks before it queues.** The job passes the current rules and the negative gate again,
  except for the age, because a fix can take days. A missing resume is compiled again. A rejected job goes back
  to `NEW` instead, and the next match judges it.
- **A new build sends the failures again by itself.** The first time a new `job-engine` starts the daemon, it
  runs `requeue --failed`, because the new build may carry the fix. A job gets at most three of these, and one
  with no confirmation after the click gets none.
- **A new resume opens the rejections again.** When the content of `master_cv.yaml` changes, the next match
  takes back the jobs that were rejected before the auditor. What the auditor rejected stays rejected until
  `requeue <id>`.

### Known gaps

In these cases the code does not keep rule 3, and one application can go out twice:

- The mail server accepts a direct e-mail, and then the connection fails. `mail.Client.Send` returns that error,
  so the job is `FAILED` like any other.
- The browser crashes after the click. The reason says `browser panic` and not `unconfirmed after submit`.
- The engine is killed, or the Mac loses power, between the click and the answer. The job is still `QUEUED`, and
  the next start takes it again.
- A failed job that waits for a person becomes `DUPLICATE` of a new copy from the ATS, and the new copy goes to
  the queue.

Other gaps:

- An answer in `qa_memory.yaml` does not know the country of the job. "Can you work in the country where the job
  is?" gets the same answer for every country.
- A question that asks whether you are a person goes to the local model, which answers it.
- A letter or a free-text answer can state something that your resume does not. Code checks only the
  technologies in it, and the signature of a letter.
- `onboard` does not notice the example projects in `master_cv.yaml`.
- `mark-applied` accepts a job that the daemon is sending at that moment, and the daemon then writes its own
  result.

## What is stored

| Path | What it holds | Who writes it |
| --- | --- | --- |
| `config/master_cv.yaml` | Who you are. The only source of facts for resumes and letters. | You, `cv save` |
| `config/profile_rules.yaml` | Which jobs you want: age, places, languages, stack, companies, pay. | You, `rules set` |
| `config/qa_memory.yaml` | Your answers to the questions that forms ask. | You |
| `config/engine.yaml` | Limits, sources, model, mailbox, alerts and browser. Each value has a default. | You, `settings set`, `secret set`, `mail connect` |
| `data/jobs.db` | Jobs, applications, answers and the state of the engine. | Every command that does not only edit `config/` |
| `data/resumes/` | The PDF of each job. | `match`, `apply`, `requeue` |
| `data/cv_history/`, `data/config_history/` | The first version of each file and the last 19. | The commands that edit files |
| `data/logs/` | `collect.log`, `apply.log`, `alerts.log` and pictures of the forms. | The agents |
| `data/browser_profile/` | The Chrome profile of the engine. | `apply` |

A file in `config/` that has an unknown key does not load. A typo then stops the command that needs the file,
with a message.

**The database** is SQLite in WAL mode (`internal/db`). Several processes use it at once, so each one waits up
to 10 seconds for the others. `requeue` also checks the status that it read. When the daemon moved the job
first, it changes nothing and says so (`ErrStatusChanged`).

| Table | What it holds |
| --- | --- |
| `jobs` | Each stored posting, with its status, reason, score, audit and resume |
| `applications` | Each attempt and each application by hand, with its column and note |
| `replies` | What each company answered: the kind, the subject and the sender |
| `companies` | The boards that the engine reads |
| `source_runs` | Each run of each source. The waits between runs are counted from here |
| `adapter_state` | The failures in a row of each ATS |
| `us_visa_sponsors` | The companies in the USCIS H-1B data |
| `kv` | Single facts, such as the time of the next application and the pause |

`embeddings` is still created and nothing uses it. It comes from the time when the AI ran on Ollama.

Migrations are numbered files in `internal/db/migrations`. The engine applies the missing ones when it opens the
database. Add a new file for each change, and never edit one that already ran.

**To save a file in `config/`**, a command locks the folder, edits the lines of what changed, reads the result
back, and compares it with what was asked. It keeps a copy, writes a draft next to the file, checks that the
file did not change meanwhile, and renames the draft over it (`internal/cli/config_file.go`).

## Agents, time and restarts

`launchd install` writes two LaunchAgents in `~/Library/LaunchAgents`. They keep working when the app is closed.

- `com.jobengine.collect` runs `cycle`: collect, match, then read the answers.
- `com.jobengine.apply` runs `apply --daemon`.

**The cycle keeps its own clock.** `launchd` skips the runs that fall while the Mac sleeps.

**A change restarts them.** Each agent exits when the engine or one of the four files changed and then stayed
still for 15 seconds. `launchd` starts it again, at most once every 5 minutes. That is why a new build or a new
setting needs no command.

**A restart does not bring the next application forward.** The time of the next one is in the database. A
shorter interval counts from the last application, and the wait is never longer than the longest interval. When
the day reached its limit, the next one waits for midnight.

**A pause waits for the application in progress.** `pause` leaves a mark in the database, and the daemon looks
at it before it takes a job.

**The Mac stays awake on AC power** while the agents run (`application.keep_awake`). On battery it sleeps as
usual between runs.

## How the app and the engine talk

The app starts `job-engine` with arguments, gives it text or a secret on standard input, and reads the answer
from its output. A report is JSON, and a simple change answers in text. There is no server and no shared
library, so what the app does with your jobs, you can also do in a terminal.

| In the app | Command |
| --- | --- |
| Status, and the eye of the cat | `status --json`, `onboard --json`, `launchd install`, `launchd uninstall`, `pause`, `resume` |
| Vagas | `jobs --json`, `jobs show <id> --json`, `requeue --json`, `mark-applied --json` |
| Candidaturas | `applications --json`, and its `move`, `note`, `add` and `remove` |
| Currículo | `cv show`, `cv save` |
| Configurações | `settings`, `rules`, `models`, `mail` and `secret set omlx` |
| The welcome | `import`, `onboard`, and those of Configurações |

- **Each report has a `schema` number.** The app refuses a number that it does not know, and says that it is
  incomplete.
- **Both sides test the same files.** The Go tests compare each report with
  `internal/cli/testdata/*.golden.json`, and the Swift tests decode the same files. A field that the engine
  renames or removes breaks a test of the app.
- **The engine speaks English and the app speaks Portuguese.** A reason such as `coverage 60% < 75%` comes from
  the engine. `JobReason.swift` and the other `…Text.swift` files turn it into a sentence.
- **A command that hangs is stopped** after 60 seconds. `requeue` has 10 minutes for each job, because it may
  compile a resume, and `import` has 30.
- **A secret is stored only when it works.** `mail connect` takes the address and the password as JSON and logs
  in first. `secret set omlx` refuses a key that oMLX refuses, and stores it unchecked when oMLX is closed.

## Inside the app

`macos/Sources` has two targets.

- **`KalicoCore`** has no interface. It runs the engine, decodes the reports, and holds the state of the screens
  in models: `JobsModel`, `BoardModel`, `ResumeModel`, `SettingsModel`, `SearchRulesModel`, `OnboardingModel`
  and `UpdateModel`. All the Swift tests are here.
- **`KalicoApp`** has the views, with one folder for each screen, and `KalicoModel`, which follows the status.

**How a screen stays current.** While the window is in sight, the app asks for the status every 10 seconds and
as soon as the database changes. It repeats the checks of the setup every 5 minutes. A covered window stops
asking, and an open page of Configurações still reads its file again when the file changes. `SerialRefresh` lets
one read run at a time and joins the requests that arrive meanwhile.

**How an edit is saved.** A setting or a card goes to the engine as you change it, and a note when you leave it.
The screen says why when the engine refuses. The resume waits for **Salvar**. Quitting waits for the edits that
are still on their way (`AppDelegate`).

**How the state of the engine reaches the screen.** `Health` turns the report into one of seven cases: off,
working, paused, restarting, failed, running in another folder, or running from another app. The eye, the title
of Status and the switch all follow it.

**How it looks.** `Design/` holds the colors (`Ink`), the gradient (`Glow`), the letters (`Lettering`) and the
shared controls. A color has a dark and a light value, and the lines and the softer texts have a stronger one
for more contrast. The text size, the contrast and the motion reach every view through the environment (`Look`).
The contrast and the motion also follow the accessibility settings of the Mac. `Brand/` draws the cat. The
system draws its moving eye as layers, because a SwiftUI animation redraws the whole window.

**How it updates.** The app asks GitHub for the latest release. It installs one only when the same Developer ID
team signed both the disk image and the app inside, with the same identifier and the expected version. A copy
without a version tag or without a Developer ID never asks (`UpdateTrust`, `InstalledApp`). The agents then
restart with the new engine, like after any new build.

## Why it is built this way

- **The app starts the engine and does not link to it.** The engine existed first and works on Linux too. This
  way it stays the only program that writes the database.
- **Code checks what the AI writes.** A small local model makes things up. It proposes, and code compares each
  line of the resume with yours, and each choice with the options of the form.
- **A CAPTCHA that nobody sees is not a barrier.** Lever loads hCaptcha on every form. The attempt stops at a
  challenge on the screen, or at a Turnstile that does not pass.
- **Lists are answered with a click on the option.** On real Greenhouse forms, typing the answer and pressing
  Enter chose the wrong option or none.
- **The engine applies without a mailbox when it can.** Jobs that need an e-mail, and those on Greenhouse, which
  may send a code, wait in the queue instead of failing.
- **Words that are also skills match only as written.** "A solid foundation" is not Foundation, and
  "cursor-based pagination" is not Cursor.
- **ESCO, the European list of skills, adds synonyms only to skills that the engine already knows.** It adds 44
  to the built-in ones. Matching any label would add 82 false synonyms to SQL, Git, Agile and Machine Learning.
- **Alerts go to the mailbox of the engine, and to macOS.** There is one for each application sent, for each
  interview, offer or rejection, for each ATS that pauses, for a source that refuses three requests or is
  paused, and for the jobs in `REVIEW_GEO`. A problem that repeats sends one every 2 hours at most. The engine
  skips its own messages when it reads the mailbox, by the `[Kalicat]` at the start of the subject. Older ones
  start with `[Kalico]`.
- **YAML comes from `go.yaml.in/yaml/v3`,** because `gopkg.in/yaml.v3` is archived.

Some comments in the code have a number such as `§5.5`. They point to the first specification of the engine,
which is not in this repository.

## Where to change what

| To | Change |
| --- | --- |
| Read a new job site | A `FeedFetcher` or a `BoardFetcher` in `internal/collector`, its entry in `config.Sources`, and `collector.go` for its limit and its place in the list |
| Fill the form of a new ATS | An `Adapter` in its own file in `internal/applicator`, its line in `Adapters`, and its host in `internal/job/ats.go` |
| Add a rule for jobs | `config.ProfileRules`, `internal/rules`, and `config/profile_rules.example.yaml` |
| Let the app change a setting | `config.EngineSettings`, then `EngineSettings.swift` and a page in `Settings/` |
| Show something new from the engine | The report in `internal/cli`, its golden file, then the type in `KalicoCore` |
| Add a status | `internal/job/job.go`, its group in `internal/cli/jobs.go`, its place in `internal/cli/status.go`, its case in `FoundJob.swift`, and its words in `JobsText.swift` and `JobReason.swift` |
| Store something new | A migration in `internal/db/migrations` |

```text
cmd/job-engine/        entry point
internal/cli/          one file for each command, and the reports for the app
internal/app/          puts the configuration, the database and the services together
internal/config/       reads, checks and edits the four files
internal/db/           SQLite, migrations and the queries
internal/job/          postings, statuses, salaries, company names, ATS addresses
internal/geo/          countries, regions and cities from free text
internal/textutil/     plain text, accents and phrase matching
internal/collector/    sources, limits for each host, discovery of boards
internal/rules/        profile_rules.yaml and language detection
internal/matcher/      duplicates, skills, ranking, auditor
internal/llm/          oMLX and the optional cross-encoder
internal/resume/       tailoring, checks and the PDF
internal/applicator/   checks, browser, forms, letters, daemon, answers
internal/mail/         IMAP and SMTP
internal/notify/       e-mails to you and macOS notifications
macos/                 the app: Sources/, Tests/, Bundle/ and scripts/
scripts/overnight.sh   a first start that waits for the tools, oMLX and config/READY
```

The packages depend on each other in one direction. `cli` uses `app`, `app` builds the services, and the
services use `db`, `config` and `job`. `job` and `config` know nothing about the database.

## Tests

- `make check` runs `gofmt`, `go vet` and the Go tests. The form tests open copies of the Greenhouse, Lever and
  Ashby forms in your Chrome, or in `$CHROME_BIN`. Without a browser they are skipped.
- `swift test --package-path macos` runs the tests of `KalicoCore`. They need Xcode, as the README says.
- After you change a report on purpose, write its golden file again. For `status`, run
  `go test ./internal/cli -run '^TestStatusJSON$' -update`.
- GitHub runs only the Go part, on Linux. Nothing builds the app there.

## Kalico and Kalicat

The app was called Kalico until December 2026. The name that you see and the repository changed. The Go
module, the Swift targets, the `com.jobengine.*` identifiers and the folder
`~/Library/Application Support/Kalico` keep the old name. Your data stays where it was, and for macOS it is the
same app, because the identifier and the signature did not change.
