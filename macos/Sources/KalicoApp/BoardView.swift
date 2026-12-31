import KalicoCore
import SwiftUI

struct BoardView: View {
    let model: KalicoModel
    let board: BoardModel
    @State private var isAdding = false

    var body: some View {
        TimelineView(.everyMinute) { minute in
            let phrasing = Phrasing(now: minute.date)
            VStack(spacing: 0) {
                if let error = board.readError {
                    CardRow(
                        symbol: "exclamationmark.triangle.fill", color: .red,
                        title: "Não foi possível ler as candidaturas",
                        detail: board.isLoaded ? "O que está na tela pode estar desatualizado." : "Tente de novo.",
                    ) {
                        EngineMessage(error.explanation)
                    } action: {
                        Button("Tentar de novo") {
                            Task { await board.refresh() }
                        }
                    }
                    .padding([.horizontal, .top], 16)
                }
                if board.isLoaded, board.cards.isEmpty {
                    emptyBoard
                } else {
                    BoardColumns(board: board, phrasing: phrasing)
                }
            }
            .inspector(isPresented: isInspecting) {
                if let card = board.selectedCard {
                    CardInspector(card: card, board: board, phrasing: phrasing)
                }
            }
        }
        .navigationTitle("Candidaturas")
        .navigationSubtitle(board.summary(model.status?.quota))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Adicionar candidatura", systemImage: "plus") { isAdding = true }
                    .disabled(!board.isLoaded)
            }
        }
        .sheet(isPresented: $isAdding) {
            AddApplicationSheet(board: board)
        }
    }

    private var emptyBoard: some View {
        ContentUnavailableView {
            Label("Nenhuma candidatura ainda", systemImage: "paperplane")
        } description: {
            Text("Cada currículo que o Kalicat enviar vira um cartão. Mova o cartão quando a empresa responder.")
        } actions: {
            Button("Adicionar uma feita por fora") { isAdding = true }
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
