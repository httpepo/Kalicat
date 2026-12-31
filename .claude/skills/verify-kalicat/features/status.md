# Status

Status says whether Kalicat works, what needs the person, and what it did lately. Its switch turns Kalicat on and off, and a button holds the applications while the search goes on. The eye of the cat, at the bottom of the sidebar, says the same on every screen.

## Sub-features

- `status-headline` says the state in one sentence, with the last search and the next application.
- `status-switch` turns Kalicat off at once, and on after a question.
- `status-pause` holds the applications and lets them go on.
- `status-attention` lists what needs the person, with a button that leads there.
- `status-trouble` shows an engine that stopped or restarts, with the message of the engine.
- `status-activity` lists what happened, and the line of the day.

## How to get to it (user POV)

- Choose `Status` in the sidebar, choose `Visualizar > Status` in the menu bar, or press Command 4.
- Choose the block with the eye at the bottom of the sidebar, on any screen.
- At the end of the welcome, choose `Ver o Status` or `Entrar sem ligar`.
- `Configurações > Geral` has the same switch and the same pause.

## Driving it with kalicat-verify

Preconditions:

- A fresh launch with the default data.
- `kalicat-verify doctor` is all `ok`.
- In the same shell call, `A="$(kalicat-verify where user)/Library/LaunchAgents"`.

- **Open it from the eye.** Run `kalicat-verify click "Funcionando"`, `kalicat-verify wait "O Kalicat está funcionando"` and `kalicat-verify tree "Atividade"`. The sentence has the last search and the next application.
- **Hold the applications.** Run `kalicat-verify click "Pausar envios"`, `kalicat-verify wait "Os envios estão pausados"` and `kalicat-verify engine status | grep PAUSED`. The eye says `Envios pausados`.
- **Let them go on.** Run `kalicat-verify click "Retomar envios"`, `kalicat-verify wait "O Kalicat está funcionando"` and `kalicat-verify engine status | grep -c PAUSED | grep 0`.
- **Turn it off.** Run `kalicat-verify click "Kalicat ligado"`, `kalicat-verify wait "O Kalicat está desligado"` and `ls "$A" | wc -l | grep 0`. No question shows, and the two files of the agents are gone.
- **Take back the question.** Run `kalicat-verify click "Kalicat ligado"`, `kalicat-verify wait "Ligar o Kalicat?"`, `kalicat-verify proof status-question`, `kalicat-verify key esc`, `kalicat-verify wait "Ligar o Kalicat?" --gone` and `ls "$A" | wc -l | grep 0`. It is still off.
- **Turn it on.** Run `kalicat-verify click "Kalicat ligado"`, `kalicat-verify wait "enviar até 20 currículos por dia"`, `kalicat-verify click "Ligar"`, `kalicat-verify wait "O Kalicat está funcionando"` and `ls "$A" | grep -c com.jobengine | grep 2`.
- **See the search stop.** Make launchd answer that the agents ended with an error. Run `kalicat-verify agents failed`, `kalicat-verify click "Verificar de novo"`, `kalicat-verify wait "O Kalicat parou"`, `kalicat-verify tree "the test broke the search on purpose"` and `kalicat-verify proof status-stopped`. The eye is red and says `Com erro`.
- **See it restart, and come back.** Run `kalicat-verify agents restarting`, `kalicat-verify click "Verificar de novo"`, `kalicat-verify wait "O Kalicat está reiniciando"`, `kalicat-verify agents well`, `kalicat-verify click "Verificar de novo"` and `kalicat-verify wait "O Kalicat está funcionando"`.
- **Close oMLX.** Run `kalicat-verify model off`, `kalicat-verify click "Verificar de novo"`, `kalicat-verify wait "A inteligência artificial não está pronta"`, `kalicat-verify model on`, `kalicat-verify click "Verificar de novo"` and `kalicat-verify wait "A inteligência artificial não está pronta" --gone`.
- **Follow an answer to its card.** Run `kalicat-verify click "Ver o cartão" --nth 1` and `kalicat-verify wait "Heading \"Paper Crane, Senior iOS Engineer\""`. The board opens with the details of that card.
- **Follow the failures.** Run `kalicat-verify key cmd+4`, `kalicat-verify click "Ver as falhas"` and `kalicat-verify wait "Falharam\" = \"2\" [selected]"`.
- **Follow the decisions.** Run `kalicat-verify menu Visualizar Status`, `kalicat-verify click "Ver as vagas"` and `kalicat-verify wait "Precisa de você\" = \"4\" [selected]"`.
- **Proof.** Run `kalicat-verify click "Status"` and `kalicat-verify proof status`. The picture has the cat on the line of the day, and both lists.

## Gotchas

- The screen asks the engine by itself every 10 seconds, and at once after a change in the data. After `agents` or `model`, use `Verificar de novo` instead of waiting.
- `Falta a lista de empresas que patrocinam visto` is always there, because the example rules ask for it. It is not a failure.
- With `--data empty`, the switch is off and the list says `Nenhuma atividade ainda.`.
- Turning it on here starts nothing. It proves the question, the command, and the files that the engine writes.
- Every state of this screen repeats in the eye of the sidebar. A change here has to be looked at there too.
