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
                } else if let work {
                    SearchingLabel(work)
                }
                Spacer()
                if case let .summary(answers, checks) = onboarding.step, answers.summary(checks).canTurnOn {
                    Button("Entrar sem ligar") { leave(.status) }
                        .buttonStyle(.pill(.quiet, .large))
                        .disabled(onboarding.isWorking)
                }
                mainButton
            }
        }
    }

    private var work: String? {
        switch onboarding.step {
        case .search: "Guardando e verificando…"
        case .summary: "Ligando o Kalicat…"
        case .hello, .source, .model, .mail, .running: nil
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
