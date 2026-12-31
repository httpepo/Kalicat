import KalicoCore
import SwiftUI

struct MailStep: View {
    private enum Field {
        case address
        case password
    }

    private static let success = "Entrou na caixa de entrada."
    private static let failure = "Não entrou na caixa de entrada. Confira o endereço e a senha de app."

    let onboarding: OnboardingModel
    @Bindable var answers: OnboardingAnswers
    @FocusState private var focus: Field?
    @Environment(\.textScale) private var scale

    var body: some View {
        StepPage(
            title: "Um e-mail só para o Kalicat",
            text: "Ele envia candidaturas e lê os códigos e as respostas das empresas. Não use seu e-mail pessoal.",
        ) {
            LabeledBlock(title: "E-mail") {
                TextField("E-mail", text: $answers.address, prompt: Text(""))
                    .textContentType(.emailAddress)
                    .lettering(.long)
                    .fieldBox(height: 40)
                    .focused($focus, equals: .address)
                    .onSubmit { isConnected ? onboarding.next() : focus(.password) }
                    .accessibilityLabel("E-mail do Kalicat")
                    .revealed(when: focus == .address)
            }
            LabeledBlock(title: "Senha de app") {
                HStack(spacing: 8) {
                    SecureField("Senha de app", text: $answers.password, prompt: FieldPrompt(passwordPrompt).body)
                        .lettering(.long)
                        .fieldBox(height: 40, hasProblem: hasFailed)
                        .focused($focus, equals: .password)
                        .onSubmit(submit)
                        .accessibilityLabel("Senha de app")
                    Button("Testar", action: test)
                        .buttonStyle(.pill(.secondary, height: 40))
                        .disabled(!answers.canTestMail)
                }
                result
                    .frame(maxWidth: .infinity, minHeight: 22 * scale, alignment: .topLeading)
                    .revealed(by: focus == .password || answers.mailState != .untested ? answers.mailState : nil)
            }
        }
        .task { await answers.testKnownMail() }
        .takesTheKeyboard { focus = .address }
        .announces(news)
    }

    private var passwordPrompt: String {
        answers.hasKnownPassword ? "Guardada nas Chaves do Mac" : "Não é a senha da conta"
    }

    @ViewBuilder
    private var result: some View {
        switch answers.mailState {
        case .untested:
            Text("Fica guardada nas Chaves do Mac, nunca em um arquivo.")
                .lettering(.support)
                .foregroundStyle(.textMuted)
        case .testing:
            SearchingLabel("Entrando na caixa de entrada…")
        case .connected:
            HStack(spacing: 7) {
                Image(systemName: "checkmark.circle")
                    .symbolSize(14)
                    .accessibilityHidden(true)
                Text(Self.success)
                    .lettering(.name)
            }
            .foregroundStyle(.accentText)
        case let .failed(error):
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.failure)
                    .lettering(.name)
                    .foregroundStyle(.danger)
                EngineMessage(error.explanation)
            }
        }
    }

    private var news: String? {
        switch answers.mailState {
        case .untested, .testing: nil
        case .connected: Self.success
        case .failed: Self.failure
        }
    }

    private var hasFailed: Bool {
        if case .failed = answers.mailState { true } else { false }
    }

    private var isConnected: Bool {
        if case .connected = answers.mailState { true } else { false }
    }

    private func submit() {
        if isConnected || answers.password.isEmpty && !answers.canTestMail {
            onboarding.next()
        } else if answers.canTestMail {
            test()
        } else {
            focus(.address)
        }
    }

    private func focus(_ field: Field) {
        focus = field
    }

    private func test() {
        Task { await answers.testMail() }
    }
}
