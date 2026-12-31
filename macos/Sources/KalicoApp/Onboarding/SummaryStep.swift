import KalicoCore
import SwiftUI

struct SummaryStep: View {
    let onboarding: OnboardingModel
    let summary: OnboardingSummary
    let leave: (Screen) -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        StepPage(
            title: summary.canTurnOn ? "Falta só ligar" : "Falta pouco",
            text: summary.canTurnOn
                ? summary.promise
                : "O Kalicat ainda não pode ligar. Entre, termine o que falta e ligue na tela Status.",
        ) {
            VStack(spacing: 0) {
                ForEach(summary.rows) { row in
                    Rule()
                    HStack(alignment: .top, spacing: 12) {
                        Text(row.name)
                            .lettering(.body)
                            .foregroundStyle(.textSecondary)
                            .frame(width: 96 * scale, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.text)
                                .lettering(.body, .medium)
                                .foregroundStyle(.title)
                            if let advice = row.advice {
                                Text(advice)
                                    .lettering(.support)
                                    .foregroundStyle(.textSecondary)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 12)
                    .accessibilityElement(children: .combine)
                }
            }
            if let failure = onboarding.failure {
                FailureCard(failure: failure) {
                    Button("Entrar sem ligar") { leave(.status) }
                }
            }
        }
    }
}
