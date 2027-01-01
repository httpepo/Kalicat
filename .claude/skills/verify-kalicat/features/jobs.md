# Vagas

Vagas lists the jobs that Kalicat found in the last 30 days and did not send a resume to. It says why each one stopped, and lets the person send it to the queue, say that they applied, or open the posting.

## Sub-features

- `jobs-groups` shows five groups with their counts, and sections inside each one.
- `jobs-read` shows the reason in plain words, the skills that match and that lack, and the text of the posting.
- `jobs-queue` sends a job to the queue, and asks first when the resume may have arrived before.
- `jobs-again` sends a job that did not fit the resume back to the evaluation.
- `jobs-rules` moves a job that waits to `Fora das regras` while the rules refuse it, and back.
- `jobs-applied` takes a job off the list as applied by hand, after a question, and puts it on the board.
- `jobs-open` opens the posting in the browser.
- `jobs-several` acts on several jobs at once.

## How to get to it (user POV)

- Open the app. It starts in Vagas.
- Choose `Vagas` in the sidebar, choose `Visualizar > Vagas` in the menu bar, or press Command 1.
- In Status, choose `Ver as vagas` or `Ver as falhas`.
- To act on a job, use the buttons next to its text, the menu of the right button on its row, or the actions of VoiceOver on its row.
- To open the posting, use `Abrir a vaga`, a double click on the row, or Return.

## Driving it with kalicat-verify

Preconditions:

- A fresh launch with the default data.
- `kalicat-verify doctor` is all `ok`.

- **Read a job.** Choose a job in the list. Run `kalicat-verify click "Kite Freight"` and `kalicat-verify wait "Pede GraphQL, e seu currículo não tem."`. The right side has the reason, `Falta` with GraphQL, `Você tem` with Swift and SwiftUI, and the posting under `O que diz a vaga`.
- **Walk with the keys.** Press Down, then type the start of a company. Run `kalicat-verify key down`, `kalicat-verify wait "3 de 4"`, `kalicat-verify key v e n` and `kalicat-verify wait "4 de 4"`. The choice moves to Cobalto and then to Ventania.
- **Open the posting.** Press Return, then double click another row. Run `kalicat-verify key return`, `kalicat-verify click "Cobalto" --double` and `kalicat-verify outside | grep -c "https://\(ventania\|cobalto\).example"`. The answer is `2`.
- **Choose several.** Press Command A, then click one row and Shift click another. Run `kalicat-verify key cmd+a`, `kalicat-verify wait "4 vagas escolhidas"`, `kalicat-verify click "Opal Dental, Senior"`, `kalicat-verify click "Kite Freight" --shift` and `kalicat-verify wait "2 vagas escolhidas"`. The right side has one set of buttons for all of them.
- **Send to the queue with the button.** Choose one job and `Mandar para a fila`. Run `kalicat-verify click "Opal Dental, Senior"`, `kalicat-verify click "Mandar para a fila"`, `kalicat-verify wait "Opal Dental foi para a fila."` and `kalicat-verify engine jobs | grep "queue .*Opal Dental"`. The row leaves the group, and `Na fila` has one more.
- **Send with the right button.** Open the menu of a row. Run `kalicat-verify click "Kite Freight, iOS" --right`, `kalicat-verify pick "Mandar para a fila"` and `kalicat-verify wait "Kite Freight foi para a fila."`.
- **Send with VoiceOver.** Do the action of the row. Run `kalicat-verify action "Cobalto, Mobile" "Mandar para a fila"` and `kalicat-verify wait "Cobalto foi para a fila."`.
- **Take back the question.** Choose `Já me candidatei` and press Escape. Run `kalicat-verify click "Ventania, iOS"`, `kalicat-verify click "Já me candidatei"`, `kalicat-verify wait "Você já se candidatou a esta vaga?"`, `kalicat-verify key esc`, `kalicat-verify wait "Você já se candidatou" --gone` and `kalicat-verify tree "Ventania, iOS"`. The job is still there.
- **Say that you applied.** Choose it again and press Return. Run `kalicat-verify click "Já me candidatei"`, `kalicat-verify wait "nos próximos 120 dias"`, `kalicat-verify key return`, `kalicat-verify wait "Ventania saiu da lista."` and `kalicat-verify engine applications | grep "Ventania .*manual"`. The board has the card, and the group shows `Nada precisa de você`.
- **Retry a failure.** Run `kalicat-verify click "Falharam"`, `kalicat-verify click "Harbor Lane, iOS"`, `kalicat-verify click "Mandar para a fila"` and `kalicat-verify wait "Harbor Lane foi para a fila."`. No question shows, because this one did not arrive.
- **Retry one that may have arrived.** Run `kalicat-verify click "Coral Bank, Senior"`, `kalicat-verify click "Mandar para a fila"`, `kalicat-verify wait "Enviar de novo para Coral Bank?"`, `kalicat-verify proof jobs-question`, `kalicat-verify click "Cancelar"`, `kalicat-verify wait "Enviar de novo" --gone` and `kalicat-verify engine jobs | grep "failed .*Coral Bank"`. The question tells the person to look at their mail first, and Cancel changes nothing.
- **Evaluate again.** Run `kalicat-verify click "Não combinaram"`, `kalicat-verify click "Pico Frame, Senior"`, `kalicat-verify click "Avaliar de novo"`, `kalicat-verify wait "Pico Frame vai ser avaliada de novo."`, `kalicat-verify click "Na fila"` and `kalicat-verify wait "Esperam a avaliação, 2"`.
- **See what the rules refused.** Run `kalicat-verify click "Fora das regras"`, `kalicat-verify wait "Já têm seu currículo, 1"` and `kalicat-verify tree "Fechadas, 1"`.
- **Change the rules under a job.** Ask for a higher pay in dollars. Run `kalicat-verify key cmd+,`, `kalicat-verify click "Busca"`, `kalicat-verify click "Salário mínimo por mês em dólares"`, `kalicat-verify key cmd+a`, `kalicat-verify type "14000"`, `kalicat-verify key return`, `kalicat-verify key esc`, `kalicat-verify wait "Fora das regras\" = \"4"`, `kalicat-verify click "Kite Freight, iOS"`, `kalicat-verify wait "por mês. Seu mínimo é"` and `kalicat-verify engine jobs | grep "out .*Kite Freight"`. Kite Freight pays less, so it left the queue.
- **Change them back.** Run `kalicat-verify key cmd+,`, `kalicat-verify click "Busca"`, `kalicat-verify click "Salário mínimo por mês em dólares"`, `kalicat-verify key cmd+a`, `kalicat-verify type "6000"`, `kalicat-verify key return`, `kalicat-verify key esc`, `kalicat-verify wait "Fora das regras\" = \"3"` and `kalicat-verify engine jobs | grep "queue .*Kite Freight"`. It is in the queue again.
- **Proof.** Run `kalicat-verify click "Na fila"` and `kalicat-verify proof jobs-queue`. The picture has six jobs under `Vão ser enviadas` and two under `Esperam a avaliação`.

## Gotchas

- The buttons act on every chosen job. After Command A, click one row before a step about one job.
- `Mandar para a fila` is off while one of the chosen jobs cannot go to the queue, such as Ventania.
- Type in the list with `key`, one letter at a time. `type` is for text fields.
- The queue of this copy sends nothing, whatever the text says, because no agent runs.
- Part of a name is enough only when no other control starts with it. `Mandar para a fila` is a button, and `Na fila` is a group.
