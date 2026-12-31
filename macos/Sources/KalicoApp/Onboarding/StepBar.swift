import KalicoCore
import SwiftUI

struct StepBar: View {
    let onboarding: OnboardingModel
    let leave: (Screen) -> Void

    var body: some View {
        if onboarding.step.number != nil {
            HStack(spacing: 12) {
                if onboarding.canGoBack {
                    Button("Voltar", action: onboarding.goBack)
                        .buttonStyle(.pill(.quiet, .large))
                        .keyboardShortcut(.cancelAction)
                        .padding(.leading, -20)
                }
                Spacer()
                mainButton
            }
        }
    }

    @ViewBuilder
    private var mainButton: some View {
        Group {
            if case let .summary(answers, checks) = onboarding.step {
                let summary = answers.summary(checks)
                if summary.canTurnOn {
                    Button("Ligar o Kalicat", action: onboarding.next)
                        .disabled(!onboarding.canAdvance)
                } else {
                    Button("Entrar sem ligar") { leave(summary.needsResume ? .resume : .status) }
                }
            } else {
                Button("Continuar", action: onboarding.next)
                    .disabled(!onboarding.canAdvance)
            }
        }
        .buttonStyle(.pill(.primary, .large))
        .keyboardShortcut(.defaultAction)
    }
}

extension OnboardingModel {
    func next() {
        Task { await advance() }
    }
}
