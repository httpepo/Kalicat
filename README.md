# Kalicat

Kalicat looks for jobs, writes a resume for each one from your own, and applies for you. Everything runs on your
Mac: the history is a SQLite file, the AI runs in [oMLX](https://github.com/jundot/omlx), and the forms are
filled in your Chrome. It uses no paid service.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/images/vagas-dark.png">
  <img alt="The Vagas screen of Kalicat, with a list of jobs and the chosen one next to it" src="docs/images/vagas-light.png">
</picture>

The jobs in the picture are invented. The app is in Portuguese.

There are two parts. `Kalicat.app` is the Mac app. `job-engine` is the program inside it that does the work, and
you can also use it alone, in a terminal.

- [ARCHITECTURE.md](ARCHITECTURE.md) explains how it works inside and how it decides.
- [CHANGELOG.md](CHANGELOG.md) lists what changed.

**Kalicat sends real applications in your name.** It sends nothing until you turn it on. Read
[Before you turn it on](#before-you-turn-it-on) first.

## What you need

- A Mac with Apple Silicon and macOS 26 or later.
- `brew install typst poppler`. The first writes the PDF, and the second reads it back.
- Google Chrome. Without it, the engine downloads a Chromium of its own on first use.
- [oMLX](https://github.com/jundot/omlx) with a chat model. The examples use `gemma-4-12B-it-oQ4e-mtp`, which
  takes about 8.5 GB of memory. You download it in oMLX, where you also set the memory limit and how long a
  model stays loaded.
- A mailbox only for Kalicat, with an app password. It sends applications, reads security codes, and receives
  the answers of companies. Do not use your personal one.
- Optional: `brew install pandoc`, for the few forms that refuse a PDF.

Status says when `typst`, `pdftotext`, oMLX or the mailbox is missing.

## Install the app

1. Download the disk image from the [latest release](https://github.com/httpepo/Kalicat/releases/latest), and
   open it.
2. Drag Kalicat to Applications. Do it before you turn Kalicat on, because macOS keeps running the engine from
   the place where you turned it on.
3. Open it. Apple notarized the app, so macOS opens it without a warning.

To build it yourself, you need Xcode 26 and Go 1.26. Run `make app`, and move `macos/build/Kalicat.app` to
`/Applications`.

The app keeps its files in `~/Library/Application Support/Kalico`. From then on only that folder counts. A
change to `config/` in this repository does nothing to the app.

**If you used the app when it was called Kalico**, your data is already there. If Kalico is on, its two agents
still run the engine inside `Kalico.app`, and Status says so. Turn it off and on again in Kalicat, and only then
delete `Kalico.app`. Do it before you turn a place off in **Configurações > Busca**, because the old engine
stops at a rule like that.

## First launch

While the app has no resume, it asks for what it needs in five steps:

1. Where your resume is. It copies the data from a folder that you choose, or starts from the examples. It never
   changes the folder that it copies from.
2. The oMLX key and the model.
3. The mailbox.
4. What jobs you look for.
5. Whether to turn it on. **Entrar sem ligar** opens the app and sends nothing.

## Before you turn it on

Kalicat starts to work as soon as you turn it on. The first application can leave right away, and the next ones
follow every 20 to 40 minutes, up to 20 a day.

1. If you brought your data from before, look at **Vagas > Na fila**. The approved jobs there get your resume
   first.
2. Read `config/qa_memory.yaml` in the folder of the app. The engine copies these answers into the forms. Check
   the ones about work permits, visas and degrees for each country you apply to. When a required question has no
   answer there, the AI answers it.
3. See what it would do. The first two commands find jobs and put the good ones in the queue. The third fills
   the form of the next one and sends nothing. A picture of the form goes to `data/logs/`.

   ```bash
   cd ~/Library/Application\ Support/Kalico
   /Applications/Kalicat.app/Contents/Helpers/job-engine collect
   /Applications/Kalicat.app/Contents/Helpers/job-engine match
   /Applications/Kalicat.app/Contents/Helpers/job-engine apply --dry-run
   ```

4. Set a low limit in **Configurações > Geral** for the first days.

## The screens

**The eye of the cat** shows how the engine is, on every screen. It is open while the engine works, looks around
during a search, is half closed while applications are paused, turns red after an error, and closes when Kalicat
is off.

**Vagas** lists the jobs found in the last 30 days that did not get your resume, in five groups: those that need
you, the queue, those that failed, those that your resume does not fit, and those outside your rules. Next to
the list you read the posting, why it stopped, and what your resume has and lacks. You can open the posting,
send the job to the queue, or say that you applied yourself. Queued and failed jobs, and those that wait for
your decision, stay however old they are. The field above the list searches the five groups by company, title
and place, and Command F goes to it.

**Candidaturas** is a board of the applications sent. A card starts in Enviado. It moves to Confirmado,
Entrevista, Proposta or Encerrado when the company writes to the mailbox. You can also drag it and write a note
on it. An e-mail does not move a card that you moved. After a month without news, any card goes to Encerrado
with the tag Expirou. An invitation, an offer or a move of yours brings it back. **Adicionar candidatura** adds
one that you made elsewhere.

**Currículo** shows `master_cv.yaml` as the resume it becomes, and you edit it in place. Saving keeps your
comments. It writes nothing when the file changed outside the app or when the result would not be a valid
resume.

**Status** says whether Kalicat works, what needs your attention, and what it did lately, with a line of the
day. The switch turns it on and off, and it keeps working after you close the app. **Pausar envios** finishes
the application in progress and holds the next ones, while the search goes on.

**Configurações** changes the limits, the alerts, the model, the mailbox and what jobs you look for. These go to
`engine.yaml` and `profile_rules.yaml`, and your comments stay. The theme, the text size, the contrast, the
motion and the updates are preferences of the app.

**Updates.** The app looks for a new version on GitHub when it opens, every six hours, and when you choose
**Procurar atualizações…** in its menu. **Atualizar** downloads it, checks who signed it, and replaces the app.
A copy that you build updates itself only from a version tag and with a Developer ID. An app installed with
Homebrew gives you the command instead, `brew upgrade --cask kalicat`. In **Configurações > Atualizações** you
can stop the search, or choose to update in the app even with Homebrew.

## The four files

They are in `config/`, and git ignores them, so your data never goes to the repository. A key that Kalicat does
not know is an error, so a typo does not pass in silence. Each file has an example next to it with most of its
options.

| File | What you write in it |
| --- | --- |
| `master_cv.yaml` | Your resume: contacts, the titles you accept, skills with their other names, experience, projects, education, awards and volunteering. The AI writes each resume and each letter from what is here. |
| `qa_memory.yaml` | Your answers to the questions that forms ask, such as work permits, notice and time zone. An answer with `companies` is only for those companies, and the AI does not see it on the form of another. |
| `profile_rules.yaml` | The jobs you want: how recent, where, in which languages, for which stack, at which companies, and for how much. |
| `engine.yaml` | The limits, the sources, the model, the mailbox, the alerts and the browser. Every value has a default. |

The app writes the first, the third and the fourth. The first version of each one and the last 19 stay in
`data/cv_history/` and `data/config_history/`. Only you write `qa_memory.yaml`.

## Use it in a terminal

The engine works without the app, in the folder where you run it.

### Set up

```bash
make build                      # writes bin/job-engine
./bin/job-engine onboard        # creates data/ and the four files, and checks everything
```

`onboard` starts the four files from the examples. It says that `master_cv.yaml` and `qa_memory.yaml` are not
ready while they hold example values, but it does not notice the example projects, so remove those yourself. Run
it again at any time. Then store the two secrets in the Keychain:

```bash
pbpaste | ./bin/job-engine secret set omlx                      # the key from the Security screen of oMLX
security add-generic-password -s job-engine-mail -a engine -w   # asks for the app password of the mailbox
```

In `engine.yaml`, write the address of the mailbox and this command, which reads the password:

```yaml
mail:
  address: "you@example.com"
  password_command: "security find-generic-password -s job-engine-mail -w"
```

The examples are for Gmail. For another mailbox, change `imap_host` and `smtp_host` too.

`JOB_ENGINE_MAIL_PASSWORD` works too, but not for the agents of macOS, which do not get the variables of your
terminal. Check the login with `./bin/job-engine onboard --check-mail`.

Two more steps, when you need them:

- **Visas in the United States.** When a place in `profile_rules.yaml` wants a company that sponsored visas
  before, `onboard` asks for the data of the USCIS. Download the CSV of its H-1B Employer Data Hub once a year,
  and run `./bin/job-engine sync-visa-db --csv 'data/h1b_*.csv'`.
- **More names for each skill.** This one is optional. On
  [esco.ec.europa.eu](https://esco.ec.europa.eu/en/use-esco/download), choose the version "ESCO dataset -
  v1.2.1", the content "classification", the language "en" and the type "csv". The link arrives by e-mail. Copy
  `skills_en.csv` to `data/esco/`, and `onboard` says how many names it added.

### Commands

```bash
./bin/job-engine collect                 # find jobs (--source remoteok for one source)
./bin/job-engine match                   # compare them with your resume, and write one for each to data/resumes/
./bin/job-engine apply --dry-run         # fill the next form and send nothing
./bin/job-engine apply                   # one real application (--job 42 for a certain job)

./bin/job-engine status                  # the day, the queue, the failures and the sources
./bin/job-engine status --review         # the jobs that wait for your decision
./bin/job-engine jobs                    # the jobs of the last 30 days without an application, and why
./bin/job-engine jobs show 42            # what job 42 says, and what you have and lack for it

./bin/job-engine requeue 42              # send job 42 again (--failed for all but the unconfirmed ones)
./bin/job-engine mark-applied 42         # you applied to job 42 by hand
./bin/job-engine applications            # the board; also move, note, add and remove

./bin/job-engine pause                   # hold the next applications
./bin/job-engine resume                  # apply again
./bin/job-engine settings show           # the settings that the app can change
./bin/job-engine settings set application.max_per_day=10
./bin/job-engine rules show              # what the search looks for
./bin/job-engine models                  # the models in oMLX
./bin/job-engine mail check              # log in to the mailbox
./bin/job-engine import ~/old/kalico     # copy config/ and data/ from another folder
```

`job-engine <command> --help` explains each one.

### Keep it running

```bash
./bin/job-engine launchd install         # run it in the folder of the project
./bin/job-engine launchd uninstall
```

This is what the switch of the app does. It installs two LaunchAgents in `~/Library/LaunchAgents`: one collects,
matches and reads the answers every hour, and the other applies. They restart by themselves when the engine or
one of the four files changes, and write to `data/logs/`. `launchd print` shows them first.
`launchd install --interval 600` starts a round every 10 minutes, and each site still waits its own minimum.

On Linux, run `./bin/job-engine cycle` and `./bin/job-engine apply --daemon` as two services that start again
after a failure, such as systemd units with `Restart=on-failure`. Both exit on purpose when the engine or one of
the four files changes.

## When something goes wrong

- **Nothing gets to the queue.** The rules are strict on purpose. `status` counts the jobs in each step, and
  `match` says how many each check removed.
- **An application failed.** `status` and **Vagas > Falharam** say why. Fix the cause, then use `requeue <id>`.
  A new build sends the failures again by itself, up to three times each.
- **An application failed after the click.** It may have reached the company. Look at the mailbox and at the
  site first, and use `requeue <id>` only when it did not arrive.
- **The form asks something with no answer.** Write the answer in `qa_memory.yaml`, then use `requeue <id>`.
- **Only you can apply.** Some sites want an account, a CAPTCHA or a video. Apply by hand, then use
  `mark-applied <id>`. For a queued job, do it before you apply, so that the engine does not take it meanwhile.
- **A job was rejected for a skill that you have.** Add the skill to `master_cv.yaml`. The next match opens
  those jobs again. For a job that the AI rejected, use `requeue <id>`.
- **You applied to a job that Kalicat never found.** Use `applications add --company <name> --title <title>`. It
  also keeps the engine away from that company for 120 days. For what an earlier version of the engine sent, add
  `--channel greenhouse`, or the site it used, and `--confirmed <day>` when the company confirmed.
- **A site is paused.** Three failures in a row pause it for 24 hours. Look at `data/logs/failed-*.png`, then
  use `status --reset-breakers`.
- **"is oMLX running?"** Open oMLX. For **"oMLX refused the API key"**, store the key again. For **"model ...
  missing"**, choose a model that `models` lists.
- **The mailbox works in the terminal and not in the agents.** Use `password_command` with the Keychain.
- **macOS asks for App Management after each build.** `make build` signs the engine with the Apple Development
  certificate of your keychain, so macOS keeps the permission until the certificate is renewed. Without a
  certificate, each build is a new program to macOS.

## Develop

```bash
make check                          # gofmt, go vet and the Go tests
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --package-path macos    # the tests of the app
```

The app needs Xcode, and the Command Line Tools are not enough. `DEVELOPER_DIR` says where Xcode is, for a Mac
where `xcode-select -p` shows the Command Line Tools. `make app` finds Xcode by itself.

The form tests use your Chrome, or `$CHROME_BIN`, and are skipped without one. The engine is about 150 MB,
because the language detection carries its models. Read [ARCHITECTURE.md](ARCHITECTURE.md) for the folders, the
rules that the code keeps, and where to change what.

## Publish a version

You need a Developer ID certificate, and a notary profile saved with `xcrun notarytool store-credentials`. One
profile serves all the apps of the same developer account.

1. In [CHANGELOG.md](CHANGELOG.md), move what is under Unreleased to a section for the version, and add its link
   at the bottom. Commit it to `main`.
2. Tag that commit and build the disk image. The result is `macos/build/Kalicat-1.0.0.dmg`, signed and
   notarized.

   ```bash
   git tag -a v1.0.0 -m "Kalicat 1.0.0"
   KALICO_NOTARY_PROFILE=<profile> make dmg
   ```

3. Publish it. The notes are the section of the changelog and how to install.

   ```bash
   git push origin v1.0.0
   gh release create v1.0.0 macos/build/Kalicat-1.0.0.dmg --title "Kalicat 1.0.0" --notes-file <notes> --verify-tag
   ```

`make dmg` publishes nothing. The installed apps look for the latest release with a tag like `v1.0.0` and a file
named `Kalicat-1.0.0.dmg`, and they skip prereleases. They ask GitHub without a login, so the repository must be
public.

`make dmg` also writes `macos/build/kalicat.rb`, the Homebrew cask of that version. Publish the release, then
add the cask to the tap, once:

```bash
git clone https://github.com/httpepo/homebrew-tap
cp macos/build/kalicat.rb homebrew-tap/Casks/
cd homebrew-tap && git add Casks/kalicat.rb && git commit -m "feat(kalicat): add the cask" && git push
```

After that, the workflow of the tap reads each new release and updates the cask. People install the app with
`brew install --cask httpepo/tap/kalicat`.

Turn Kalicat off in the app before `brew uninstall --cask kalicat`, because Homebrew does not remove its two
LaunchAgents. With `--zap`, Homebrew also removes the preferences of the app. Your resume, your settings and the
history stay in `~/Library/Application Support/Kalico`.

## License

Kalicat is free software under the [GNU General Public License v3.0](LICENSE). You can use, study, share and
change it. A changed version that you distribute must stay under the same license and come with its source code.
The Gabarito font keeps its own license, the SIL Open Font License 1.1, in
[macos/Bundle/Fonts/OFL.txt](macos/Bundle/Fonts/OFL.txt). `Kalicat.app` carries these licenses and the ones of the
libraries inside it, in `Contents/Resources`.
