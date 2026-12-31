# Candidaturas

Candidaturas is a board with the applications that were sent, in five columns: Enviado, Confirmado, Entrevista, Proposta and Encerrado. A card opens its details, moves to another column, takes a note, and can be added or removed when the person applied by hand.

## Sub-features

- `board-open` opens and closes the details of a card.
- `board-move` moves a card to another column.
- `board-note` writes, changes and erases a note. No button saves it.
- `board-links` opens the posting and the resume that was sent.
- `board-add` adds an application made elsewhere, and refuses a bad link.
- `board-remove` removes one that was added by hand, after a question.
- `board-expired` shows a card without news for a month in Encerrado, with the tag Expirou.

## How to get to it (user POV)

- Choose `Candidaturas` in the sidebar, choose `Visualizar > Candidaturas` in the menu bar, or press Command 2.
- In Status, choose `Ver o cartão`.
- To open a card, click it, or walk with the arrow keys. To close it, press Escape, choose `Fechar detalhes`, or click the card again.
- To move a card, drag it to a column, choose the `Etapa` in its details, or use the actions of VoiceOver.
- To save a note, leave its field: press Escape, close the details, choose another card or another screen, or quit.
- To add an application, choose `Adicionar candidatura`.

## Driving it with kalicat-verify

Preconditions:

- A fresh launch with the default data.
- `kalicat-verify doctor` is all `ok`.

- **Open the board.** Press Command 2. Run `kalicat-verify key cmd+2` and `kalicat-verify wait "Enviado, 2 candidaturas"`. The header says `9 enviadas`.
- **Walk with the arrows.** Press Down, then Right. Run `kalicat-verify key down`, `kalicat-verify wait "Detalhes da candidatura"`, `kalicat-verify tree "Vela Robotics, Senior iOS Engineer\" = \"Enviado\" [selected]"`, `kalicat-verify key right` and `kalicat-verify wait "Atlas Grocery, iOS Engineer\" = \"Confirmado\" [selected]"`. The details follow the choice.
- **Close the details.** Press Escape. Run `kalicat-verify key esc` and `kalicat-verify wait "Detalhes da candidatura" --gone`.
- **Move in the details.** Click a card and choose another stage. Run `kalicat-verify click "Vela Robotics"`, `kalicat-verify wait "Detalhes da candidatura"`, `kalicat-verify click "Entrevista"`, `kalicat-verify wait "Entrevista, 3 candidaturas"` and `kalicat-verify engine applications | grep "interview .*Vela Robotics"`.
- **Write a note.** In the card that is open, click the field, type, and press Escape. Run `kalicat-verify click "Anotação"`, `kalicat-verify type "Ligar na sexta"`, `kalicat-verify key esc`, `kalicat-verify wait "Entrevista. Ligar na sexta"` and `kalicat-verify engine applications | grep "Vela Robotics .*Ligar na sexta"`. The card shows the note.
- **Change the note.** Replace the text, and choose another card. Run `kalicat-verify click "Vela Robotics"`, `kalicat-verify wait "Heading \"Vela Robotics"`, `kalicat-verify click "Anotação"`, `kalicat-verify key cmd+a`, `kalicat-verify type "Ligar na segunda"`, `kalicat-verify click "Meridian Rail"`, `kalicat-verify wait "Entrevista. Ligar na segunda"` and `kalicat-verify engine applications | grep "Vela Robotics .*Ligar na segunda"`.
- **Erase the note.** Empty the field, and choose another screen. Run `kalicat-verify click "Vela Robotics"`, `kalicat-verify wait "Heading \"Vela Robotics"`, `kalicat-verify click "Anotação"`, `kalicat-verify key cmd+a delete`, `kalicat-verify key cmd+1`, `kalicat-verify wait "Lista de vagas"`, `kalicat-verify key cmd+2`, `kalicat-verify wait "Entrevista. Ligar na segunda" --gone` and `kalicat-verify engine applications | grep -c "Ligar na segunda" | grep 0`. The card has no note, and its details are still open.
- **Close with the button.** Run `kalicat-verify click "Fechar detalhes"` and `kalicat-verify wait "Detalhes da candidatura" --gone`.
- **Drag a card.** Drag it to another column. Run `kalicat-verify drag "Norte Pagamentos" --to "Proposta" --to-role Group`, `kalicat-verify wait "Proposta, 2 candidaturas"` and `kalicat-verify engine applications | grep "offer .*Norte Pagamentos"`.
- **Move with VoiceOver.** Do the action of the card. Run `kalicat-verify action "Atlas Grocery" "Mover para Encerrado"`, `kalicat-verify wait "Encerrado, 3 candidaturas"` and `kalicat-verify engine applications | grep "closed .*Atlas Grocery"`.
- **Open the posting and the resume.** Run `kalicat-verify click "Lumen Bank"`, `kalicat-verify wait "Resposta da empresa"`, `kalicat-verify click "Abrir a vaga"`, `kalicat-verify click "Ver o currículo"` and `kalicat-verify outside | grep -c "lumenbank"`. The answer is `2`.
- **See an expired card.** Run `kalicat-verify click "Juniper Fit"` and `kalicat-verify wait "Expirou: passou 1 mês sem novidade."`.
- **Refuse a bad link.** Open the sheet, fill the fields with Tab between them, and type a word as the link. Run `kalicat-verify click "Adicionar candidatura"`, `kalicat-verify wait "Adicionar uma candidatura feita por fora"`, `kalicat-verify type "Usina Pixel"`, `kalicat-verify key tab`, `kalicat-verify type "iOS Engineer"`, `kalicat-verify key tab`, `kalicat-verify type "usina"` and `kalicat-verify wait "O link precisa começar com https:// ou http://."`. The button `Adicionar` is disabled.
- **Add it.** Empty the link and confirm. Run `kalicat-verify key cmd+a delete`, `kalicat-verify wait "O link precisa" --gone`, `kalicat-verify proof board-add`, `kalicat-verify click "Adicionar"`, `kalicat-verify wait "Usina Pixel, iOS Engineer"` and `kalicat-verify engine applications | grep "Usina Pixel .*manual"`. The new card is open.
- **Remove it.** Run `kalicat-verify click "Remover candidatura"`, `kalicat-verify wait "Remover a candidatura para Usina Pixel?"`, `kalicat-verify click "Remover"`, `kalicat-verify wait "Usina Pixel" --gone` and `kalicat-verify engine applications --json | grep -c "Usina Pixel" | grep 0`.
- **Quit with a note in the field.** Type and quit without closing the card. Run `kalicat-verify click "Tern Weather"`, `kalicat-verify click "Anotação"`, `kalicat-verify type "Responder hoje"`, `kalicat-verify quit`, `kalicat-verify engine applications | grep "Tern Weather .*Responder hoje"`, `kalicat-verify reopen`, `kalicat-verify key cmd+2` and `kalicat-verify wait "Confirmado. Responder hoje"`.
- **Proof.** Run `kalicat-verify proof board`. The picture has the cards in their new columns.

## Gotchas

- The open details cover the last columns. Close them before a drag to `Proposta` or `Encerrado`.
- `Proposta` is a column, a title and a button of the details. A drag needs `--to-role Group`.
- Only a card that was added by hand has `Remover candidatura`. In the default data that is Meridian Rail.
- The resume of a card in the default data is an empty file. Check that `outside` names it, not what is in it.
- `Entrevista` in the details is a control, so `click "Entrevista"` never hits the title of the column.
- The value of a card says its column, `Expirou`, the answer of the company and the note, in this order and with a period between them. A part that does not exist is left out.
- A click on a card that is already open closes it. Before a step about the field, `wait` for the title of the details.
