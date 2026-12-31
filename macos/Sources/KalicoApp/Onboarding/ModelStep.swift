import AppKit
import KalicoCore
import SwiftUI

struct ModelStep: View {
    private static let modelApp = "app.omlx"
    private static let modelAppSite = "https://github.com/jundot/omlx"

    let onboarding: OnboardingModel
    @Bindable var answers: OnboardingAnswers
    @FocusState private var isKeyFocused: Bool
    @Environment(\.textScale) private var scale

    var body: some View {
        StepPage(
            title: "A IA roda no seu Mac",
            text: "O Kalicat usa o oMLX para avaliar as vagas. Seu currículo não vai para nenhum serviço de IA.",
        ) {
            CardPanel(radius: 16) {
                server
                key
                model
            }
        }
        .announces(news)
        .task { await answers.checkModel() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if answers.model == .missing {
                check()
            }
        }
    }

    @ViewBuilder
    private var server: some View {
        switch answers.server {
        case .looking:
            SetupItem(title: "oMLX", text: Text("Procurando neste Mac…"), mark: .looking)
        case .open:
            SetupItem(title: "oMLX aberto", text: Text("Encontrado em \(answers.serverAddress)"), mark: .done)
        case .closed:
            SetupItem(
                title: "oMLX fechado", text: Text("Nada respondeu em \(answers.serverAddress)."),
                mark: .missing("power"),
            ) {
                HStack(spacing: 8) {
                    openModelApp
                    Button("Verificar de novo", action: check)
                }
                .buttonStyle(.pill(.secondary, .small))
            }
        case let .failed(error):
            SetupItem(
                title: "oMLX", text: Text("Não foi possível verificar."), error: error,
                mark: .problem("exclamationmark.triangle"),
            ) {
                Button("Verificar de novo", action: check)
                    .buttonStyle(.pill(.secondary, .small))
            }
        }
    }

    @ViewBuilder
    private var openModelApp: some View {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.modelApp) {
            Button("Abrir o oMLX") { NSWorkspace.shared.open(app) }
        } else if let site = URL(string: Self.modelAppSite) {
            Button("Baixar o oMLX") { NSWorkspace.shared.open(site) }
        }
    }

    private var key: some View {
        SetupItem(title: "Chave de acesso", text: Text(keyText), error: keyError, mark: keyMark) {
            if answers.needsKey {
                HStack(spacing: 8) {
                    SecureField("Chave de acesso", text: $answers.key, prompt: FieldPrompt("Cole a chave aqui").body)
                        .lettering(.body)
                        .fieldBox(hasProblem: answers.keyState != .missing)
                        .focused($isKeyFocused)
                        .onSubmit { answers.key.isEmpty ? onboarding.next() : storeKey() }
                        .accessibilityLabel("Chave de acesso do oMLX")
                    Button("Guardar", action: storeKey)
                        .buttonStyle(.pill(.secondary, height: 36))
                        .disabled(!answers.canStoreKey)
                }
                .revealed(when: isKeyFocused)
                .takesTheKeyboard { isKeyFocused = true }
            }
        }
    }

    private var keyMark: SetupMark {
        switch answers.keyState {
        case .stored, .unneeded: .done
        case .missing: .missing("key")
        case .refused, .failed: .problem("key")
        }
    }

    private var keyText: String {
        switch answers.keyState {
        case .stored: "Guardada nas Chaves do Mac"
        case .unneeded: "Este oMLX não pede uma chave"
        case .missing: "Copie da tela Security do oMLX."
        case .refused: "O oMLX recusou a chave. Copie de novo da tela Security."
        case .failed: "A chave não foi guardada."
        }
    }

    private var news: String? {
        switch (answers.server, answers.keyState, answers.model) {
        case (.closed, _, _): "oMLX fechado"
        case (_, .refused, _), (_, .failed, _): keyText
        case (_, _, .ready): "Modelo pronto para usar"
        default: nil
        }
    }

    private var keyError: EngineError? {
        if case let .failed(error) = answers.keyState { error } else { nil }
    }

    @ViewBuilder
    private var model: some View {
        let name = Text(answers.modelName)
            .font(.system(size: 12 * scale, design: .monospaced))
        switch answers.model {
        case .looking:
            SetupItem(title: "Modelo", text: Text("Procurando no oMLX…"), mark: .looking)
        case .ready:
            SetupItem(title: "Modelo", text: Text("\(name), pronto para usar"), mark: .done)
        case .missing:
            SetupItem(
                title: "Modelo", text: Text("\(name)\n\(answers.modelAdvice)"), mark: .missing("arrow.down.circle"),
            ) {
                Button("Já baixei, verificar") {
                    Task { await answers.lookForModel() }
                }
                .buttonStyle(.pill(.secondary, .small))
            }
        }
    }

    private func check() {
        Task { await answers.checkModel() }
    }

    private func storeKey() {
        Task { await answers.storeKey() }
    }
}

private enum SetupMark {
    case looking
    case done
    case missing(String)
    case problem(String)
}

private struct SetupItem<Controls: View>: View {
    let title: String
    let text: Text
    var error: EngineError?
    let mark: SetupMark
    @ViewBuilder let controls: Controls
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(alignment: .top, spacing: 13) {
            Group {
                switch mark {
                case .looking: Eye(mood: .searching)
                case .done: Signal(kind: .done, symbol: "checkmark")
                case let .missing(symbol): Signal(kind: .note, symbol: symbol)
                case let .problem(symbol): Signal(kind: .problem, symbol: symbol)
                }
            }
            .frame(width: 30 * scale, height: 30 * scale)
            .padding(.top, 3)
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .lettering(.long, .semibold)
                        .foregroundStyle(.title)
                    text
                        .lettering(.body)
                        .foregroundStyle(.textSecondary)
                    if let error {
                        EngineMessage(error.explanation)
                    }
                }
                .readAsOneText()
                controls
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 17)
        .padding(.vertical, 12)
        .frame(minHeight: 66 * scale)
    }
}

extension SetupItem where Controls == EmptyView {
    init(title: String, text: Text, mark: SetupMark) {
        self.init(title: title, text: text, mark: mark) { EmptyView() }
    }
}
