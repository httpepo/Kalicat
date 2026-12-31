import KalicoCore
import SwiftUI

struct UpdateRow: View {
    let update: Update
    let updates: UpdateModel

    var body: some View {
        let item = Attention(update)
        NoticeRow(kind: item.kind, symbol: item.symbol, title: item.title, detail: item.detail) {
            switch update.step {
            case let .downloading(fraction):
                GlowBar(fraction: fraction)
                    .padding(.top, 8)
            case let .failed(error): EngineMessage(error.reason)
            case .available, .installing, .installed: EmptyView()
            }
        } action: {
            switch update.step {
            case .available:
                if let command = update.channel.command {
                    CopyButton(title: "Copiar comando", text: command)
                } else {
                    Button("Atualizar", action: updates.start)
                }
            case .downloading: Button("Cancelar", action: updates.cancel)
            case .installing: SearchingLabel("Aguarde…")
            case .installed: Button("Sair e abrir", action: updates.quitAndOpen)
            case .failed: Button("Tentar de novo", action: updates.start)
            }
        }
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
            .asks(Binding(
                get: { offer },
                set: { updates.isShowingAnswer = $0 != nil },
            ))
            .tells($updates.notice)
    }

    private var offer: Question? {
        guard let answer = updates.answer, case let .found(update) = answer else { return nil }
        return switch update.channel {
        case .app:
            Question(title: answer.title, message: answer.message, answer: "Atualizar") {
                model.screen = .status
                updates.start()
            }
        case .homebrew:
            Question(title: answer.title, message: answer.message, answer: "Ver o comando") {
                model.settingsPage = .updates
            }
        }
    }
}

extension UpdateModel {
    fileprivate var notice: Notice? {
        get {
            switch answer {
            case nil, .found: nil
            case let answer?: Notice(title: answer.title, message: answer.message)
            }
        }
        set { isShowingAnswer = newValue != nil }
    }
}
