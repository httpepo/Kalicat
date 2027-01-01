---
name: verify-kalicat
description: Open a test copy of Kalicat (the SwiftUI Mac app in macos/ and the Go job-engine inside it), drive it with clicks and keys as a person does, and save pictures and engine answers as proof. Use it to prove that a change works in the real app, to reproduce a bug on a screen, or to get a picture of a screen. It never touches the installed app, its data, the Keychain, launchd or the screen of whoever uses this Mac.
---

# Verify Kalicat

Kalicat has two surfaces. People use the Mac app, which is in Portuguese. The app starts `job-engine`, a command-line program, for each read and each change. This skill drives the app, and asks the engine for a second view of what changed.

**Never drive `/Applications/Kalicat.app`, and never run `job-engine` on `~/Library/Application Support/Kalico`.** The queue there sends real applications in the name of a real person.

One script does everything. Put it on the path at the start of each shell call:

```bash
export PATH="$(git rev-parse --show-toplevel)/.claude/skills/verify-kalicat/scripts:$PATH"
```

Then read [features/README.md](features/README.md), and follow the file of the feature that you check.

## Launch

```bash
kalicat-verify launch
```

It compiles the app and the engine from the code as it is now, makes a folder with invented data, opens the app, and waits. It returns when the opening film is over and the first screen has its data, so you can click right away. That takes about 10 seconds. The first time everything compiles, so allow 10 minutes for that call. It needs Xcode 26, Go 1.26, `typst` and `pdftotext`.

- `--data full` is the default: jobs in every group, a board with nine cards, and Kalicat on.
- `--data empty` has a resume and nothing else, and Kalicat is off.
- `--data new` has no resume, so the app opens in the welcome.
- `kalicat-verify --run <name> launch` opens a second copy next to the first. Give the same `--run` to every command for it. A name that is already open is refused.

Close it with [Cleanup](#cleanup), also after a launch that failed.

## Doctor

```bash
kalicat-verify doctor
```

Run it before the first click, and again whenever something looks off. It changes nothing. It says whether the process is the one that you started, the driver answers, the window is away from the screens, the copy was built from the code as it is now, and the engine reads the invented data. One `BAD` means that this copy proves nothing: clean and launch again.

## Drive

Elements have the name that VoiceOver reads. Give the whole name, or how it starts.

```bash
kalicat-verify tree                          # everything on the screen, with names, values and states
kalicat-verify tree "Na fila"                # only the lines with this text
kalicat-verify click "Mandar para a fila"    # also --double, --right, --cmd, --shift, --role, --nth
kalicat-verify wait "foi para a fila"        # until it shows, or --gone until it leaves
kalicat-verify key cmd+s                     # also down, esc, return, tab, shift+tab, ctrl+cmd+up
kalicat-verify type "Ana"                    # into the field that has the keyboard
kalicat-verify drag "Norte Pagamentos" --to "Proposta" --to-role Group
kalicat-verify menu Visualizar Status        # the menu bar
kalicat-verify pick "Remover"                # an item of the menu that click --right opened
kalicat-verify action "Atlas Grocery" "Mover para Proposta"    # what VoiceOver offers
kalicat-verify file ~/some/folder            # the answer to a file panel, nothing to cancel it
kalicat-verify engine applications           # job-engine, on the data of this copy
kalicat-verify outside                       # links and files that the app tried to open, and what it copied
```

`kalicat-verify --help` lists the rest, and `kalicat-verify <command> --help` explains one.

- Every command exits with 1 when it could not do what you asked. Give several steps to `bash -e`, as below, and the first one that does not hold stops the rest. A `set -e` in the call itself does not: the shell tool of Claude Code ignores it.
- After an action, `wait` for the text that proves it. A click returns before the engine answers.
- When a name fits several elements, `click` lists them and does nothing. Choose with `--role` or `--nth`.
- `click` scrolls to what is out of sight. It refuses what is disabled, and what is only text.
- `engine` refuses `collect`, `apply` and `cycle`, because they talk to real job sites and companies.

```bash
bash -e <<'STEPS'
export PATH="$(git rev-parse --show-toplevel)/.claude/skills/verify-kalicat/scripts:$PATH"
kalicat-verify click "Opal Dental"
kalicat-verify click "Mandar para a fila"
kalicat-verify wait "Opal Dental foi para a fila."
kalicat-verify engine jobs | grep "queue .*Opal Dental"
kalicat-verify proof sent-to-queue
STEPS
```

## Evidence

```bash
kalicat-verify proof board-moved
```

It writes `board-moved.png` and `board-moved.txt`, the picture and the tree of the screen, in the folder of this launch: `macos/build/verify.noindex/proof/<run>/<date and time>/`. `kalicat-verify where proof` prints it. In the same folder, `steps.log` has every command with its time and its answer. Git ignores the folder, and it goes away with the worktree, so copy what has to live longer.

A proof is complete when all of this is true:

- It took the path of a person: clicks, keys and menus. `KALICO_SCREEN`, `KALICO_SETTINGS` and `KALICO_PERFORM`, which the debug build reads, skip that path and prove nothing.
- It shows the action and the state after it, not only the last screen. `steps.log` has the actions.
- You opened the picture and looked at it. The tree does not show a cut text, a wrong color or two things on top of each other.
- A change was read back from a second place: `kalicat-verify engine ...`, or the file in `"$(kalicat-verify where data)/config"`.
- The feature was reached in each way that its file lists, or the report says which way was not.

These parts are stand-ins, because the real ones reach outside this Mac or the test. Everything else is the real program.

| Part | In the test copy |
| --- | --- |
| launchd | `scripts/stand-ins/launchctl` remembers the two agents and starts nothing. The engine writes the real files of the agents, in the folder of the run. |
| oMLX | A small server that lists two models and accepts the key `test-key`. It runs no model, so the engine writes each resume without the AI. |
| Mailbox | Nothing answers at its address. Acessos says `Não entrou`. |
| Keychain | A keychain of its own, in the folder of the run. |
| Links, files, the Finder, System Settings, the clipboard | `outside` prints them. Nothing opens. |
| File panels | They never show. `file` gives the answer, and the filter of the panel is not checked. |
| Dragging a card | The app starts and receives the drag. The part of macOS in the middle is simulated. |

So this skill cannot prove a search, a match, an application, a login in a mailbox, an update of the app, or anything about the signed release, such as its icon, its accent color and its permissions. Say so in the report, and never turn the real Kalicat on to fill the gap.

## Cleanup

```bash
kalicat-verify clean
```

It closes the two processes that this run started, by their ids and only after checking that they are its own. It deletes the folder of the run, its keychain and its preferences, takes the copy out of the list of apps of macOS, and says where the proof stays. Run it at the end and after each failed try. It is safe to run twice.

## Helpers

- `scripts/kalicat-verify` is the command above.
- `scripts/seed.py` holds the invented data. Every name in it is made up. Never put a real resume, company or answer there.
- `scripts/driver.m` is the library that `launch` compiles and loads into the test copy. It clicks, reads the screen and takes the pictures from inside the app, because from outside macOS asks for permissions that a terminal here does not have.
- `scripts/engine` starts the engine of the copy with its own home folder, and only when it finds the stand-in for launchd. The app and `kalicat-verify engine` both use it.
- `scripts/stand-ins/launchctl` answers in place of launchd.

## Compare with the code before

To know whether a fault is older than your change, do the same steps on the code before it. That code may not have this skill, so take it along:

```bash
BEFORE="$(mktemp -d)/kalicat"
git worktree add --detach "$BEFORE" origin/main
mkdir -p "$BEFORE/.claude/skills"
cp -R .claude/skills/verify-kalicat "$BEFORE/.claude/skills/"
echo "$BEFORE"
"$BEFORE/.claude/skills/verify-kalicat/scripts/kalicat-verify" launch
```

Any commit can take the place of `origin/main`. The two copies share nothing, so both can be open. From there on, call the script by that path. When you finish, run its `clean`, copy the proof that you want to keep, and run `git worktree remove --force` on that folder.

## Before you change the driver

These took a wrong turn to find out, and the code does not say them:

- A window away from the screens draws and takes keys only while `occlusionState`, `isKeyWindow` and `isActive` answer as if it were in front.
- `keyWindow` answers only while a menu item is served. Without it Command A does nothing, and with it all the time Tab stops moving between fields.
- SwiftUI takes what a screen offers to the menu bar from `mainWindow`, so that one answers all the time.
- macOS refreshes a menu before it looks for a shortcut in it, but not for a simulated key. The driver asks for it, or a command that the screen turned on still looks off.
- At its first event, macOS takes the keyboard from the window of an app that is not in front. `activate` gives it back, or the first click on a text does nothing.
- Work enters the main thread through the run loop, not through the main queue, which is blocked while the app shows an alert from one of its tasks.
- SwiftUI takes the chosen file of a panel from `_securityScopedURLs`, not from `URLs`.
- The opening film takes the clicks for a third of a second after its text is gone.
- Preferences do not follow `CFFIXED_USER_HOME`. That is why each copy has its own bundle id, and why `clean` deletes them.

## When something looks wrong

- **`run main is not open`.** The app closed. If you did not close it, it crashed: read `"$(kalicat-verify where log)"` and the newest `Kalicat` report in `~/Library/Logs/DiagnosticReports`.
- **A click changes nothing.** Look at the picture first: a question may be open, or the element may be under another one. Then compare with the code before.
- **The screen shows the change, and the engine or the file does not.** Give it a second and read again. If it is still missing, the app did not save it, and that is a fault of the app.
- **Command Q does nothing.** macOS does not quit an app while one of its questions is open. Answer the question first.
- **A click waits up to half a second for no reason.** A simulated click that comes 2.05 to 2.10 seconds after another one is lost, also in an app with nothing but two buttons, so the driver waits that moment out.
