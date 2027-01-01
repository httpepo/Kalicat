# Kalicat verification map

This folder is the maintained source for verifying what people see and do in Kalicat. Read this page before you drive the app, then use the file of the feature as the recipe.

## Baseline preconditions

- Put the script on the path in each shell call: `export PATH="$(git rev-parse --show-toplevel)/.claude/skills/verify-kalicat/scripts:$PATH"`.
- Run `kalicat-verify launch`, and then `kalicat-verify doctor`. All its lines must start with `ok`.
- Never drive a copy that this verification did not launch. For a second one at the same time, use `--run <name>` in every command.
- `typst` and `pdftotext` are installed. Sending a job to the queue writes a real PDF.

The default data is invented, and each launch makes it again:

| Screen | What is there |
| --- | --- |
| Vagas | `Precisa de você` 4: Opal Dental, Kite Freight, Cobalto, Ventania. `Na fila` 3: Basalto, Nimbus Health, Garoa Labs. `Falharam` 2: Harbor Lane, Coral Bank. `Não combinaram` 2: Pico Frame, Tatu Games. `Fora das regras` 3: Rio Doce, Cacto, Papel Kraft. |
| Candidaturas | `Enviado` 2: Vela Robotics, Norte Pagamentos. `Confirmado` 2: Atlas Grocery, Tern Weather. `Entrevista` 2: Lumen Bank with a note, Meridian Rail sent by hand. `Proposta` 1: Paper Crane. `Encerrado` 2: Saguaro refused, Juniper Fit expired. |
| Currículo | Ana Prado, with 6 skills, 2 positions, 1 project, and one entry in most of the other sections. |
| Status | Kalicat is on, the last search was 18 minutes ago, and the next application is in 20 minutes. |
| Configurações | 20 applications a day, 20 to 40 minutes between them, 120 days for each company. oMLX is ready, and the mailbox does not answer. |

## Driving conventions

- Start each recipe from a fresh launch: `kalicat-verify clean`, then `kalicat-verify launch`.
- Take every command as it is written. The app is in Portuguese, so keep the accents and the quotes.
- Do the bullets in order. Each one starts where the one above it ended, so to do one alone, do first the ones above it.
- Give the steps to `bash -e`, as `SKILL.md` shows, so that the first one that does not hold stops the rest.
- Prefer names over positions, and `wait` over `sleep`.
- Do not check times, such as `há 3 h`, or the count of applications of today. They depend on the hour of the launch.

## Proof and skip reporting

- Save the state after each change with `kalicat-verify proof <name>`, and look at the picture.
- Read each change back from the engine or from the file. The recipes say where.
- Say which entry point you used. Another entry point of the same feature is not verified by it.
- Report a step that you could not reach with the command that you tried and what was missing.

## Feature entry contract

Each file starts with a title and one paragraph about what the person sees. Four sections follow, in this order.

1. `Sub-features` gives a short id and one line for each behavior.
2. `How to get to it (user POV)` lists every way in.
3. `Driving it with kalicat-verify` starts with `Preconditions:`. Each bullet has what the person does, the exact commands, and what shows.
4. `Gotchas` lists what wastes or spoils a run.

Leave out how the code works. Name only what the person does, stable names, the state that is needed, commands, and what proves it.

## Features

- [Vagas](./jobs.md) covers the groups, reading a job, searching, the queue, evaluating again, applying by hand, and acting on several jobs.
- [Candidaturas](./board.md) covers the board: moving a card in three ways, writing, changing and erasing its note, and adding and removing an application.
- [Currículo](./resume.md) covers editing in place, saving, taking changes back, problems, a file that changed outside, and quitting with changes.
- [Status](./status.md) covers turning Kalicat on and off, the pause, what needs attention, and the states of error.
- [Configurações](./settings.md) covers the limits, the search, the look, the model, the accesses and the updates.
- [Boas-vindas](./welcome.md) covers the first launch, from no resume to Kalicat on.

Not in the map yet: the opening film, the full screen, `job-engine` alone in a terminal, and all that needs a real site, mailbox, model or release.
