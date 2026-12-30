import KalicoCore
import SwiftUI

struct UpdateRow: View {
    let update: Update
    let updates: UpdateModel

    var body: some View {
        let item = Attention(update)
        CardRow(symbol: item.symbol, color: item.color, title: item.title, detail: item.detail) {
            switch update.step {
            case let .downloading(fraction): ProgressView(value: fraction)
            case .installing: ProgressView().progressViewStyle(.linear)
            case let .failed(error): EngineMessage(error.reason)
            case .available, .installed: EmptyView()
            }
        } action: {
            switch update.step {
            case .available: Button("Atualizar", action: updates.start)
            case .downloading: Button("Cancelar", action: updates.cancel)
            case .installing: EmptyView()
            case .installed: Button("Sair e abrir", action: updates.quitAndOpen)
            case .failed: Button("Tentar de novo", action: updates.start)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct UpdateCommand: View {
    let updates: UpdateModel

    var body: some View {
        Button("Procurar atualizações…") {
            Task { await updates.ask() }
        }
        .disabled(!updates.canAsk)
    }
}

extension View {
    func followsUpdates(_ model: KalicoModel) -> some View {
        modifier(UpdateFollower(model: model, updates: model.updates))
    }
}

private struct UpdateFollower: ViewModifier {
    let model: KalicoModel
    @Bindable var updates: UpdateModel

    func body(content: Content) -> some View {
        content
            .task { await updates.follow() }
            .alert(
                updates.answer?.title ?? "", isPresented: $updates.isShowingAnswer, presenting: updates.answer,
                actions: { answer in
                    if case .found = answer {
                        Button("Atualizar") {
                            model.screen = .status
                            updates.start()
                        }
                        Button("Agora não", role: .cancel) {}
                    }
                },
                message: { answer in Text(answer.message) },
            )
    }
}
