import AppKit
import KalicoCore
import SwiftUI

struct CardDetails: View {
    let card: Board.Card
    let board: BoardModel
    let phrasing: Phrasing
    @State private var question: Question?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.textScale) private var scale

    var body: some View {
        GeometryReader { space in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    BoardField(title: "Etapa") {
                        StagePicker(stage: Binding(get: { card.column }, set: { board.move(card.id, to: $0) }))
                    }
                    facts
                    if card.expired {
                        Text("Expirou: passou 1 mês sem novidade. Se a empresa responder, o cartão muda sozinho.")
                            .lettering(.support)
                            .foregroundStyle(.textSecondary)
                    }
                    if let reply = card.reply {
                        BoardField(title: "Resposta da empresa", spacing: 8) {
                            CompanyReply(reply: reply, phrasing: phrasing)
                            Text("A mensagem está no e-mail do Kalicat. Se ele entendeu errado, mude a etapa.")
                                .lettering(.support)
                                .foregroundStyle(.textMuted)
                        }
                    }
                    BoardField(title: "Anotação", spacing: 8) {
                        NoteEditor(
                            text: Binding(get: { board.note(of: card) }, set: { board.write($0, on: card) }),
                            onEnd: board.finishNote,
                        )
                        .id(card.id)
                    }
                    Spacer(minLength: 0)
                    actions
                }
                .padding(19)
                .frame(minHeight: space.size.height)
            }
            .scrollIndicators(.never)
        }
        .card(radius: 18, edge: .lineStrong)
        .background {
            RoundedRectangle(cornerRadius: 18)
                .fill(.card)
                .shadow(color: .black.opacity(scheme == .dark ? 0.45 : 0.18), radius: 30, y: 20)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Detalhes da candidatura")
        .asks($question)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Monogram(name: card.company, size: 42)
            VStack(alignment: .leading, spacing: 0) {
                Text(card.company)
                    .lettering(.title)
                    .foregroundStyle(.title)
                Text(card.title)
                    .lettering(.body)
                    .foregroundStyle(.textSecondary)
            }
            .readAsOneText()
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Fechar detalhes", systemImage: "xmark") { board.select(nil) }
                .symbolSize(11)
                .buttonStyle(.icon(size: 28))
                .keyboardShortcut(.cancelAction)
        }
    }

    private var facts: some View {
        VStack(spacing: 2) {
            fact("Enviado", phrasing.ago(card.appliedAt))
            fact("Confirmado por e-mail", card.confirmation(phrasing))
            fact("Canal", card.channelName)
            fact("Local", card.place)
        }
    }

    private func fact(_ title: String, _ value: String) -> some View {
        HStack(spacing: 16) {
            Text(title)
                .foregroundStyle(.textSecondary)
            Spacer(minLength: 0)
            Text(value)
                .monospacedDigit()
                .foregroundStyle(.text)
                .multilineTextAlignment(.trailing)
        }
        .lettering(.body)
        .frame(minHeight: 28 * scale)
        .readAsOneText()
    }

    private var actions: some View {
        let posting = card.link.flatMap(EngineLinks.web)
        let resume = board.resume(of: card)
        return VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button("Abrir a vaga", systemImage: "arrow.up.right.square") { open(posting) }
                    .disabled(posting == nil)
                Button("Ver o currículo", systemImage: "doc.text") { open(resume) }
                    .disabled(resume == nil)
            }
            .buttonStyle(.pill(fillsWidth: true))
            if card.addedByHand {
                Button("Remover candidatura", systemImage: "trash", role: .destructive) { question = removal }
                    .buttonStyle(.pill(.destructive, fillsWidth: true))
            }
        }
    }

    private var removal: Question {
        Question(
            title: "Remover a candidatura para \(card.company)?",
            message: "O Kalicat esquece essa candidatura e pode enviar seu currículo para essa empresa.",
            answer: "Remover", isDestructive: true,
        ) { board.remove(card) }
    }

    private func open(_ target: URL?) {
        if let target {
            NSWorkspace.shared.open(target)
        }
    }
}

private struct CompanyReply: View {
    let reply: Board.Reply
    let phrasing: Phrasing

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Image(systemName: "envelope")
                    .symbolSize(11)
                    .accessibilityHidden(true)
                Text(reply.kind.title)
                    .lettering(.name)
                Spacer(minLength: 0)
                Text(phrasing.ago(reply.receivedAt))
                    .lettering(.support)
                    .monospacedDigit()
                    .foregroundStyle(.textSecondary)
            }
            .foregroundStyle(reply.ink)
            Text(reply.subject)
                .lettering(.body)
                .foregroundStyle(.text)
            Text(reply.sender)
                .lettering(.support)
                .foregroundStyle(.textSecondary)
        }
        .textSelection(.enabled)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.raised, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Resposta da empresa")
    }
}
