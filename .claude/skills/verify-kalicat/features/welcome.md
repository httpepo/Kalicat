# Boas-vindas

The welcome shows while Kalicat has no resume. In five steps it asks where the resume is, the model, the mailbox, what jobs to look for, and whether to turn Kalicat on. The person can go back in every step, and can enter without turning it on.

## Sub-features

- `welcome-source` brings the data from the folder that it found, from another folder, or from the examples.
- `welcome-model` finds oMLX, stores its key, and checks the model.
- `welcome-mail` tries the mailbox, and goes on without it.
- `welcome-search` shows the words, the places, the pay and the applications a day, and saves them.
- `welcome-summary` says what is ready and what is missing, and offers to turn Kalicat on only when it can.

## How to get to it (user POV)

- Open the app for the first time, or while its folder has no `config/master_cv.yaml`.
- Each step has `Continuar`, which Return presses too, and `Voltar`, which is also Escape.
- It ends with `Ligar o Kalicat` or with `Entrar sem ligar`.

## Driving it with kalicat-verify

Preconditions:

- A fresh launch without a resume: `kalicat-verify clean`, then `kalicat-verify launch --data new`.
- `kalicat-verify doctor` is all `ok`.
- The home folder of the copy has `Developer/kalico` with invented data, which the welcome finds.
- In the same shell call, `U="$(kalicat-verify where user)"` and `D="$(kalicat-verify where data)"`.

- **Start.** Run `kalicat-verify wait "Um gato que procura emprego por você"`, `kalicat-verify proof welcome-start`, `kalicat-verify click "Começar"` and `kalicat-verify wait "Passo 1 de 5"`. Three sources show, and the folder that was found is chosen.
- **Go back.** Run `kalicat-verify key esc`, `kalicat-verify wait "Começar"`, `kalicat-verify key return` and `kalicat-verify wait "Passo 1 de 5"`.
- **Choose a wrong folder.** Run `kalicat-verify click "Escolher outra pasta"`, `kalicat-verify file "$U/Library"` and `kalicat-verify wait "Essa pasta não tem um currículo do Kalicat"`.
- **Choose the right one.** Run `kalicat-verify click "Escolher outra pasta"`, `kalicat-verify file "$U/Developer/kalico"`, `kalicat-verify wait "Escolher outra pasta, ~/Developer/kalico"`, `kalicat-verify click "Continuar"`, `kalicat-verify wait "Passo 2 de 5"` and `cmp "$U/Developer/kalico/config/master_cv.yaml" "$D/config/master_cv.yaml"`. The resume was copied, and the folder is as it was.
- **Store the key.** Run `kalicat-verify wait "oMLX aberto"`, `kalicat-verify type "test-key"`, `kalicat-verify click "Guardar"`, `kalicat-verify wait "pronto para usar"`, `kalicat-verify click "Continuar"` and `kalicat-verify wait "Passo 3 de 5"`.
- **Go on without the mailbox.** Run `kalicat-verify wait "Não entrou na caixa de entrada."`, `kalicat-verify click "Continuar"` and `kalicat-verify wait "Passo 4 de 5"`.
- **Change the search.** Run `kalicat-verify click "Remover watchOS"`, `kalicat-verify click "Envios por dia" --at left`, `kalicat-verify wait "Envios por dia\" = \"19"`, `kalicat-verify click "Continuar"`, `kalicat-verify wait "Passo 5 de 5"`, `grep "max_per_day: 19" "$D/config/engine.yaml"` and `grep "must_have_any" "$D/config/profile_rules.yaml" | grep -c watchOS | grep 0`.
- **Read the summary.** Run `kalicat-verify wait "Falta só ligar"`, `kalicat-verify tree "enviar até 19 currículos por dia"` and `kalicat-verify proof welcome-summary`. It has a line for the resume, the AI, the mailbox and the jobs.
- **Turn it on.** Run `kalicat-verify click "Ligar o Kalicat"`, `kalicat-verify wait "A primeira busca começou."`, `kalicat-verify click "Ver o Status"`, `kalicat-verify wait "Kalicat ligado\" = \"1"` and `ls "$U/Library/LaunchAgents" | grep -c com.jobengine | grep 2`. Nothing really runs here.
- **Start from the examples.** Launch again, and take the shortest way in. Run `kalicat-verify clean`, `kalicat-verify launch --data new`, `kalicat-verify click "Começar"`, `kalicat-verify click "Começar do zero"`, `kalicat-verify click "Continuar"`, `kalicat-verify wait "Passo 2 de 5"`, `kalicat-verify click "Continuar"`, `kalicat-verify wait "Passo 3 de 5"`, `kalicat-verify click "Continuar"`, `kalicat-verify wait "Passo 4 de 5"`, `kalicat-verify click "Continuar"` and `kalicat-verify wait "Falta pouco"`. Only `Entrar sem ligar` shows, because the resume is still the example.
- **Enter without turning it on.** Run `kalicat-verify click "Entrar sem ligar"`, `kalicat-verify wait "Documento do currículo"`, `kalicat-verify tree "Desligado"` and `kalicat-verify proof welcome-examples`. It opens Currículo, with the problems to correct.

## Gotchas

- The welcome looks for `~/Developer/kalico` in the home folder. The copy has its own home folder, so it never finds the one of this Mac.
- `kalicat-verify clean` ends the run and its proof folder. The second launch of this recipe has another one, so the pictures are in two folders.
- `Começar` is a button of the first page, and `Começar do zero` is a source of the next one.
- The mailbox never answers here, so the step about it always shows the error.
- Once the data is copied, the source cannot change. Launch again to try another one.
