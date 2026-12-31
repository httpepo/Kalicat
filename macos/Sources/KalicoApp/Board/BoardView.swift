import KalicoCore
import SwiftUI

struct BoardView: View {
    let model: KalicoModel
    let board: BoardModel
    @State private var isAdding = false

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: Screen.board.title) {
                Text(board.summary)
                    .lettering(.body)
                    .monospacedDigit()
                    .foregroundStyle(.textMuted)
                    .lineLimit(1)
            } trailing: {
                Button("Adicionar candidatura", systemImage: "plus") { isAdding = true }
                    .buttonStyle(.pill())
                    .disabled(!board.isLoaded)
            }
            if let error = board.readError {
                if board.isLoaded {
                    staleNotice(error)
                } else {
                    unread(error)
                }
            }
            if board.isLoaded, board.cards.isEmpty {
                emptyBoard
            } else if board.isLoaded || board.readError == nil {
                TimelineView(.everyMinute) { minute in
                    columns(Phrasing(now: minute.date))
                }
            }
        }
        .sheet(isPresented: $isAdding) {
            AddApplicationSheet(board: board)
        }
    }

    private func columns(_ phrasing: Phrasing) -> some View {
        BoardColumns(board: board, phrasing: phrasing)
            .inspector(isPresented: isInspecting) {
                if let card = board.selectedCard {
                    CardDetails(card: card, board: board, phrasing: phrasing)
                }
            }
    }

    private var emptyBoard: some View {
        EmptyState(
            mood: .asleep, title: "Nenhuma candidatura ainda",
            text: "Cada currículo que o Kalicat enviar vira um cartão. Mova o cartão quando a empresa responder.",
        ) {
            Button("Adicionar uma feita por fora") { isAdding = true }
        }
    }

    private func unread(_ error: EngineError) -> some View {
        EmptyState(mood: .failed, title: "Não foi possível ler as candidaturas", text: error.explanation) {
            retry
        }
    }

    private func staleNotice(_ error: EngineError) -> some View {
        NoticeRow(
            kind: .problem, symbol: "exclamationmark.triangle", title: "Não foi possível ler as candidaturas",
            detail: "O que está na tela pode estar desatualizado.",
        ) {
            EngineMessage(error.explanation)
        } action: {
            retry
        }
        .padding(.horizontal, 12)
    }

    private var retry: some View {
        Button("Tentar de novo") {
            Task { await board.refresh() }
        }
    }

    private var isInspecting: Binding<Bool> {
        Binding(
            get: { board.selectedCard != nil },
            set: { isPresented in
                if !isPresented {
                    board.select(nil)
                }
            },
        )
    }
}
