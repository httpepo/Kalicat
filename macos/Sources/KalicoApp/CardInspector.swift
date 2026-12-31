import AppKit
import KalicoCore
import SwiftUI

struct CardInspector: View {
    let card: Board.Card
    let board: BoardModel
    let phrasing: Phrasing
    @State private var isConfirmingRemoval = false

    var body: some View {
        Form {
            Section {
                HStack(spacing: 10) {
                    Monogram(name: card.company)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(card.company)
                            .font(.headline)
                        Text(card.title)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
                .readAsOneText()
            }
            Section {
                Picker("Etapa", selection: Binding(get: { card.column }, set: { board.move(card.id, to: $0) })) {
                    ForEach(Board.Column.allCases) { column in
                        Text(column.title)
                    }
                }
                LabeledContent("Enviado", value: phrasing.ago(card.appliedAt))
                LabeledContent("Confirmado por e-mail", value: card.confirmedAt.map(phrasing.ago) ?? "ainda não")
                LabeledContent("Canal", value: card.channelName)
                if let location = card.location {
                    LabeledContent("Local", value: location)
                }
            } footer: {
                if card.expired {
                    Text("Expirou: passou 1 mês sem novidade. Se a empresa responder, o cartão muda sozinho.")
                }
            }
            if let reply = card.reply {
                Section {
                    LabeledContent(reply.kind.title, value: phrasing.ago(reply.receivedAt))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reply.subject)
                        Text(reply.sender)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .textSelection(.enabled)
                } header: {
                    Text("Resposta da empresa")
                } footer: {
                    Text("A mensagem está no e-mail do Kalicat. Se ele entendeu errado, mude a etapa.")
                }
            }
            Section("Anotação") {
                NoteEditor(
                    text: Binding(get: { board.note(of: card) }, set: { board.write($0, on: card) }),
                    onEnd: board.finishNote,
                )
                .id(card.id)
            }
            Section {
                let posting = card.link.flatMap(EngineLinks.web)
                let resume = board.resume(of: card)
                Button("Abrir a vaga", systemImage: "arrow.up.right.square") { open(posting) }
                    .disabled(posting == nil)
                Button("Ver o currículo enviado", systemImage: "doc.richtext") { open(resume) }
                    .disabled(resume == nil)
                if card.addedByHand {
                    Button("Remover", systemImage: "trash", role: .destructive) { isConfirmingRemoval = true }
                        .confirmationDialog(
                            "Remover a candidatura para \(card.company)?", isPresented: $isConfirmingRemoval,
                        ) {
                            Button("Remover", role: .destructive) { board.remove(card) }
                            Button("Cancelar", role: .cancel) {}
                        } message: {
                            Text("O Kalicat esquece essa candidatura e pode enviar seu currículo para essa empresa.")
                        }
                }
            }
        }
        .formStyle(.grouped)
        .inspectorColumnWidth(min: 250, ideal: 270)
    }

    private func open(_ target: URL?) {
        if let target {
            NSWorkspace.shared.open(target)
        }
    }
}
