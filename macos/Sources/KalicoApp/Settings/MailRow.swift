import KalicoCore
import SwiftUI

struct MailRow: View {
    let model: KalicoModel
    let settings: EngineSettings.Mail
    @State private var isChanging = false
    @State private var wasTested = false
    @Environment(MailConnection.self) private var mail

    var body: some View {
        let health = MailHealth(mail.state, settings)
        VStack(alignment: .leading, spacing: 0) {
            AccessRow(symbol: "envelope", title: "E-mail do Kalicat", detail: detail) {
                if !isChanging {
                    StateLabel(wasTested && health == .connected ? "Entrou agora" : health.label, health.kind)
                    if health != .unset, health != .withoutPassword {
                        Button("Testar", action: test)
                            .disabled(health == .entering)
                    }
                    Button(health == .unset ? "Configurar" : "Trocar") { isChanging = true }
                        .disabled(health == .entering)
                }
            }
            if isChanging {
                MailForm(address: settings.isConfigured ? settings.address : "") { isConnected in
                    isChanging = false
                    finish(isConnected)
                }
            } else if case let .failed(error) = health {
                ProblemNote(
                    title: "Não foi possível entrar. Confira a internet ou troque a senha.", reason: error.explanation,
                )
                .padding(EdgeInsets(top: 0, leading: AccessRow<EmptyView>.textMargin, bottom: 12, trailing: 16))
            }
        }
        .task {
            if health == .untested {
                await mail.check()
            }
        }
        .onChange(of: health) { before, _ in
            if before == .entering, !isChanging {
                AccessibilityNotification.Announcement(health.label).post()
            }
        }
    }

    private var detail: String {
        let purpose = "Envia candidaturas e lê códigos e respostas."
        return settings.isConfigured && !isChanging ? "\(settings.address). \(purpose)" : purpose
    }

    private func test() {
        Task {
            await mail.check()
            wasTested = true
        }
    }

    private func finish(_ isConnected: Bool) {
        wasTested = isConnected
        Task {
            if isConnected {
                await model.reload()
            } else if settings.isConfigured, settings.hasPassword {
                await mail.check()
            }
        }
    }
}

private struct MailForm: View {
    private enum Field {
        case address
        case password
    }

    let close: (_ isConnected: Bool) -> Void
    @State private var address: String
    @State private var password = ""
    @FocusState private var focus: Field?
    @Environment(MailConnection.self) private var mail
    @Environment(SettingsModel.self) private var settings
    @Environment(\.textScale) private var scale

    init(address: String, close: @escaping (_ isConnected: Bool) -> Void) {
        self.address = address
        self.close = close
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            field("E-mail") {
                TextField("", text: $address, prompt: FieldPrompt("vagas@exemplo.com").body)
                    .accessibilityLabel("E-mail")
                    .textContentType(.emailAddress)
                    .focused($focus, equals: .address)
                    .onSubmit { focus = .password }
            }
            field("Senha de app") {
                SecureField("", text: $password, prompt: FieldPrompt("Não é a senha da conta").body)
                    .accessibilityLabel("Senha de app")
                    .focused($focus, equals: .password)
                    .onSubmit(connect)
            }
            outcome
            HStack(spacing: 8) {
                Button("Testar e guardar", action: connect)
                    .buttonStyle(.pill(.primary))
                    .disabled(!canConnect)
                Button("Cancelar", action: cancel)
                    .buttonStyle(.pill(.quiet))
                    .disabled(mail.isTesting)
            }
        }
        .frame(maxWidth: 330 * scale, alignment: .leading)
        .padding(EdgeInsets(top: 2, leading: AccessRow<EmptyView>.textMargin, bottom: 16, trailing: 16))
        .onExitCommand(perform: cancel)
        .task {
            mail.forgetResult()
            focus = address.isEmpty ? .address : .password
        }
        .onChange(of: address) { mail.forgetResult() }
        .onChange(of: password) { mail.forgetResult() }
    }

    @ViewBuilder
    private var outcome: some View {
        switch mail.state {
        case .testing: SearchingLabel("Entrando na caixa de entrada…")
        case let .failed(error):
            ProblemNote(
                title: "Não foi possível entrar. Confira o e-mail e a senha de app.", reason: error.explanation,
            )
        case .untested, .connected:
            Text("Fica guardada nas Chaves do Mac, nunca em um arquivo.")
                .lettering(.support)
                .foregroundStyle(.textMuted)
        }
    }

    private func field(_ title: String, @ViewBuilder _ input: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .lettering(.name)
                .foregroundStyle(.title)
                .accessibilityHidden(true)
            input()
                .lettering(.body)
                .fieldBox()
        }
    }

    private var canConnect: Bool {
        address.contains("@") && !password.isEmpty && !mail.isTesting
    }

    private func connect() {
        guard canConnect else { return }
        Task {
            await mail.connect(address: address, password: password)
            if case .connected = mail.state {
                await settings.refresh()
                close(true)
            }
        }
    }

    private func cancel() {
        guard !mail.isTesting else { return }
        mail.forgetResult()
        close(false)
    }
}

extension MailHealth {
    fileprivate var kind: StateLabel.Kind {
        switch self {
        case .connected, .untested: .fine
        case .entering: .missing
        case .unset, .withoutPassword, .failed: .problem
        }
    }
}
