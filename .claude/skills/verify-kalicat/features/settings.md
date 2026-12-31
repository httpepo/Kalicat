# Configurações

Configurações has seven pages in place of the sidebar: Geral, Busca, Aparência, Modelo de IA, Acessos, Acessibilidade and Atualizações. Each control saves at once, without a button. The first four and Acessos write to the files of Kalicat and keep their comments, and the look belongs to the app.

## Sub-features

- `settings-limits` changes the applications a day, the time between them, the wait for each company, and the alerts.
- `settings-search` changes the words, the places and the lowest pay of the search.
- `settings-look` changes the theme, the size of the text, the contrast and the motion.
- `settings-model` tests oMLX, changes its key, and chooses the model.
- `settings-access` shows the mailbox, the browser, the permissions and the programs, and chooses another browser.
- `settings-updates` looks for a new version.
- `settings-follow` shows a change that another program made to the files.

## How to get to it (user POV)

- Choose the gear at the bottom of the sidebar, choose `Kalicat > Configurações…` in the menu bar, or press Command comma.
- Choose a page on the left. To leave, choose `Voltar` or press Escape.
- In Status, `Abrir Acessos` opens that page when the mailbox has a problem.
- `Kalicat > Procurar atualizações…` in the menu bar looks for a new version from any screen.

## Driving it with kalicat-verify

Preconditions:

- A fresh launch with the default data.
- `kalicat-verify doctor` is all `ok`.
- In the same shell call, `C="$(kalicat-verify where data)/config"`.

- **Open it.** Press Command comma. Run `kalicat-verify key cmd+,` and `kalicat-verify wait "Envios por dia\" = \"20"`.
- **Change a limit.** Choose the plus. Run `kalicat-verify click "Envios por dia" --at right`, `kalicat-verify wait "Envios por dia\" = \"21"`, `sleep 1`, `grep "max_per_day: 21" "$C/engine.yaml"` and `grep "This comment must survive" "$C/engine.yaml"`.
- **Reach the least wait.** Choose the minus three times. Run `kalicat-verify click "Espera por empresa" --at left`, `kalicat-verify click "Espera por empresa" --at left`, `kalicat-verify click "Espera por empresa" --at left`, `kalicat-verify wait "Espera por empresa\" = \"90 dias"`, `kalicat-verify click "Espera por empresa" --at left`, `sleep 1` and `grep "company_cooldown_days: 90" "$C/engine.yaml"`. The minus stops at 90.
- **Turn off an alert.** Run `kalicat-verify click "Avisar no Mac"`, `kalicat-verify wait "Avisar no Mac\" = \"0"`, `sleep 1` and `grep "mac_notification: false" "$C/engine.yaml"`.
- **Change the file outside.** Run `sed -i '' 's/max_per_day: 21/max_per_day: 7/' "$C/engine.yaml"` and `kalicat-verify wait "Envios por dia\" = \"7"`. The screen follows by itself.
- **Change the words of the search.** Run `kalicat-verify click "Busca"`, `kalicat-verify click "Remover UIKit"`, `kalicat-verify wait "Remover UIKit" --gone`, `kalicat-verify click "Adicionar palavra"`, `kalicat-verify type "Kotlin Multiplatform"`, `kalicat-verify key return`, `kalicat-verify wait "Remover Kotlin Multiplatform"`, `sleep 1` and `grep "must_have_any.*Kotlin Multiplatform" "$C/profile_rules.yaml"`.
- **Turn off a place.** Run `kalicat-verify click "Remoto em Portugal"`, `kalicat-verify wait "Remoto em Portugal\" = \"0"`, `sleep 1` and `grep -A 3 "country: \"Portugal\"" "$C/profile_rules.yaml" | grep "disabled: true"`. The place stays in the file, turned off.
- **Change the lowest pay.** Type a pay for a month and press Return. Run `kalicat-verify click "Salário mínimo por mês em reais"`, `kalicat-verify key cmd+a`, `kalicat-verify type "15000"`, `kalicat-verify key return`, `sleep 1` and `grep -c "BRL: 180000" "$C/profile_rules.yaml" | grep 2`. The file has the pay for a year.
- **Change the look.** Run `kalicat-verify click "Aparência"`, `kalicat-verify click "Claro."`, `kalicat-verify wait "Claro. Para lugares com muita luz.\" [selected]"`, `kalicat-verify proof settings-light`, `kalicat-verify click "Acessibilidade"`, `kalicat-verify click "Tamanho do texto" --at right`, `kalicat-verify wait "Tamanho do texto\" = \"110%"` and `kalicat-verify proof settings-large`. The first picture is light, and the second has larger letters.
- **Lose oMLX.** Run `kalicat-verify click "Modelo de IA"`, `kalicat-verify wait "oMLX conectado"`, `kalicat-verify model off`, `kalicat-verify click "Testar"`, `kalicat-verify wait "O oMLX não respondeu"`, `kalicat-verify model on`, `kalicat-verify click "Testar"` and `kalicat-verify wait "O oMLX respondeu"`.
- **Change the key.** Try a wrong one, and then the right one. Run `kalicat-verify click "Trocar"`, `kalicat-verify type "wrong-key"`, `kalicat-verify click "Guardar"`, `kalicat-verify wait "O oMLX recusou essa chave."`, `kalicat-verify key cmd+a`, `kalicat-verify type "test-key"`, `kalicat-verify click "Guardar"`, `kalicat-verify wait "Guardada nas Chaves do Mac."` and `kalicat-verify tree "O oMLX respondeu"`.
- **Choose a model.** Run `kalicat-verify click "Qwen3-14B-4bit"`, `kalicat-verify wait "Qwen3-14B-4bit, Baixado no oMLX.\" [selected]"`, `sleep 1` and `kalicat-verify engine models | grep "\* Qwen3-14B-4bit"`.
- **Choose a browser.** Run `kalicat-verify click "Acessos"`, `kalicat-verify wait "Pasta dos dados"`, `kalicat-verify click "Escolher"`, `kalicat-verify file "/System/Applications/Calculator.app"`, `kalicat-verify wait "Usar o padrão"`, `grep "chrome_path.*Calculator" "$C/engine.yaml"`, `kalicat-verify click "Usar o padrão"` and `kalicat-verify wait "Usar o padrão" --gone`. The stand-in for the panel takes any file.
- **Open the folder of the data.** Run `kalicat-verify click "Abrir no Finder"` and `kalicat-verify outside | grep "Application%20Support/Kalico"`.
- **Look for a version.** Run `kalicat-verify click "Atualizações"`, `kalicat-verify wait "Este Kalicat não se atualiza sozinho"`, `kalicat-verify menu Kalicat "Procurar atualizações…"`, `kalicat-verify wait "OK"` and `kalicat-verify key return`. A copy that was built here says that only published versions update themselves.
- **Leave, and open again.** Run `kalicat-verify key esc`, `kalicat-verify wait "Lista de vagas"`, `kalicat-verify quit`, `kalicat-verify reopen`, `kalicat-verify menu Kalicat "Configurações…"`, `kalicat-verify click "Acessibilidade"` and `kalicat-verify wait "Tamanho do texto\" = \"110%"`. The look is as you left it.
- **Proof.** Run `kalicat-verify click "Geral"` and `kalicat-verify proof settings-general`.

## Gotchas

- The control changes before the file does. Give the engine a second before you read the file.
- A number with minus and plus is one element. `--at left` is the minus, and `--at right` is the plus.
- A pay is saved on Return, on Tab, on a click elsewhere, and on leaving the page. While it is typed, it is not.
- `Segundo plano` always says `Desligado`, because macOS does not know the agents of a test copy.
- `Não entrou` in the row of the mailbox is right. A login that works needs a real mailbox, so it is not covered.
- What `Programas que ele usa` says, and the button about oMLX, depend on what this Mac has installed.
