# Currículo

Currículo shows the resume of the person as a page, and every text of the page is edited in place. Saving writes only the lines that changed in `master_cv.yaml`, and keeps the comments of the file. Nothing is written while the resume has a problem, or when the file changed outside the app.

## Sub-features

- `resume-edit` changes a text in the page or in the fields on the right.
- `resume-save` saves with the button or with Command S.
- `resume-discard` takes back everything that was not saved, after a question.
- `resume-items` adds, orders and removes skills, titles, positions and the rest.
- `resume-undo` brings back what was removed.
- `resume-problems` refuses to save an invalid resume, and leads to the field.
- `resume-outside` notices a change made to the file by another program.
- `resume-quit` asks before the app closes with changes.

## How to get to it (user POV)

- Choose `Currículo` in the sidebar, choose `Visualizar > Currículo` in the menu bar, or press Command 3.
- To go to a section, choose it in the list on the left.
- To add an item, choose `Adicionar ...` at the end of its list.
- To order items, drag them, press Control Command Up or Down, or use the menu of the right button.
- To remove an item, use its button, Control Command Delete, or the menu of the right button.
- To leave with changes, press Command Q or the red button of the window.

## Driving it with kalicat-verify

Preconditions:

- A fresh launch with the default data.
- `kalicat-verify doctor` is all `ok`.
- In the same shell call, `F="$(kalicat-verify where data)/config/master_cv.yaml"`.

- **Open it.** Press Command 3. Run `kalicat-verify key cmd+3` and `kalicat-verify wait "Nome completo\" = \"Ana Prado"`. `Salvar` and `Descartar alterações` are disabled.
- **Edit and save.** Click the phone, replace it, and press Command S. Run `kalicat-verify click "Telefone"`, `kalicat-verify key cmd+a`, `kalicat-verify type "+55 81 91111-1111"`, `kalicat-verify wait "Alterações não salvas"`, `kalicat-verify key cmd+s`, `kalicat-verify wait "Currículo salvo."`, `grep "81 91111-1111" "$F"` and `grep "This comment must survive" "$F"`. The file has the new phone and its comment.
- **Add a skill.** Choose `habilidade`, type and press Return. Run `kalicat-verify click "Adicionar habilidade"`, `kalicat-verify wait "Nome\" [has the keyboard]"`, `kalicat-verify type "Combine"`, `kalicat-verify key return` and `kalicat-verify wait "Button \"Combine\""`.
- **Order with a drag.** Run `kalicat-verify drag "XCTest, 6 anos" --to "Swift, 8 anos"` and `kalicat-verify tree " anos" | head -1 | grep XCTest`. XCTest is the first skill.
- **Order with the keys.** Run `kalicat-verify key ctrl+cmd+down` and `kalicat-verify tree " anos" | head -1 | grep "Swift, 8 anos"`. The chosen skill goes down one place.
- **Discard.** Choose `Descartar alterações` and confirm. Run `kalicat-verify click "Descartar alterações"`, `kalicat-verify wait "Descartar suas alterações?"`, `kalicat-verify click "Descartar"`, `kalicat-verify wait "Button \"Combine\"" --gone` and `kalicat-verify wait "Alterações não salvas" --gone`. The skills are in the order of the file again.
- **Remove and undo.** Use the menu of the right button, and then Command Z. Run `kalicat-verify click "StoreKit, 2 anos" --right`, `kalicat-verify pick "Remover"`, `kalicat-verify wait "Você removeu StoreKit."`, `kalicat-verify tree "Desfazer"`, `kalicat-verify key cmd+z` and `kalicat-verify wait "Button \"StoreKit, 2 anos\""`.
- **Add a title.** Go to the last section, and add a title from there. Run `kalicat-verify click "Certificações" --role Button`, `kalicat-verify click "Adicionar título"`, `kalicat-verify type "Mobile Engineer"`, `kalicat-verify key return`, `kalicat-verify click "Salvar"`, `kalicat-verify wait "Alterações não salvas" --gone` and `grep "Mobile Engineer" "$F"`.
- **Refuse a problem.** Empty the e-mail and save. Run `kalicat-verify click "E-mail"`, `kalicat-verify key cmd+a delete`, `kalicat-verify click "Salvar"`, `kalicat-verify wait "1 problema no currículo, Nada foi salvo."`, `kalicat-verify proof resume-problem`, `kalicat-verify click "Ir para Dados pessoais"`, `kalicat-verify wait "E-mail\" [has the keyboard]"` and `grep "ana@example.org" "$F"`. The file still has the old address.
- **Fix it.** Run `kalicat-verify type "ana.prado@example.org"`, `kalicat-verify key cmd+s`, `kalicat-verify wait "problema no currículo" --gone` and `grep "ana.prado@example.org" "$F"`.
- **Change the file outside.** Leave a change on the screen, and change the file with another program. Run `kalicat-verify click "Telefone"`, `kalicat-verify key cmd+a`, `kalicat-verify type "+55 81 92222-2222"`, `kalicat-verify wait "Alterações não salvas"`, `sed -i '' 's/last_name: "Prado"/last_name: "Pereira"/' "$F"`, `kalicat-verify wait "O currículo mudou fora do app"`, `kalicat-verify click "Carregar o arquivo"`, `kalicat-verify wait "Manter na tela"`, `kalicat-verify click "Carregar o arquivo"` and `kalicat-verify wait "Nome completo\" = \"Ana Pereira"`. The change on the screen is gone, as the question said.
- **Quit with changes.** Type, press Command Q and cancel. Then press the red button, and save on the way out. Run `kalicat-verify click "Telefone"`, `kalicat-verify key cmd+a`, `kalicat-verify type "+55 81 93333-3333"`, `kalicat-verify wait "Alterações não salvas"`, `kalicat-verify key cmd+q`, `kalicat-verify wait "Salvar as alterações do currículo?"`, `kalicat-verify proof resume-quit`, `kalicat-verify click "Cancelar"`, `kalicat-verify wait "Salvar as alterações do currículo?" --gone`, `kalicat-verify click "CloseButton"`, `kalicat-verify wait "Salvar as alterações do currículo?"`, `kalicat-verify click "Salvar"`, `sleep 2`, `kalicat-verify reopen`, `kalicat-verify key cmd+3`, `kalicat-verify wait "93333-3333"` and `grep "93333-3333" "$F"`.
- **Break the file.** Run `echo "personal: [" > "$F"`, `kalicat-verify wait "O currículo não abriu"` and `kalicat-verify tree "Abrir o arquivo"`. The app says what is wrong, and offers the file.
- **Proof.** Run `kalicat-verify proof resume-broken`. The picture has the message of the engine.

## Gotchas

- The page and the fields on the right show the same text. Two elements have the name `Empresa`, and `--nth` chooses one.
- A button like `Remover Rebuilt the checkout...` shows only while its position is the chosen one. Click a text of the position first.
- Typing back the saved text is not a change. `Salvar` goes off and no message shows.
- The answer to Command S is long. Wait for how it starts, `Currículo salvo.`.
- `click "Salvar"` in the question of quitting closes the app, so the next command needs `reopen`.
