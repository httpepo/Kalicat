import KalicoCore
import SwiftUI

struct SearchStep: View {
    let onboarding: OnboardingModel
    @Bindable var answers: OnboardingAnswers

    var body: some View {
        @Bindable var search = answers.search
        StepPage(
            title: "O que você procura?", text: "O Kalicat descarta o que ficar fora disso antes de avaliar.",
        ) {
            SearchRulesForm(
                look: .step, rules: $search.draft, newTerm: $answers.newTerm, advance: onboarding.next,
            ) {
                LabeledBlock(title: "Envios por dia") {
                    QuantityStepper(
                        title: "Envios por dia", text: "\(answers.applicationsPerDay)", width: 30, isLarge: true,
                        lower: answers.perDay.lower.map { fewer in { answers.applicationsPerDay = fewer } },
                        raise: answers.perDay.higher.map { more in { answers.applicationsPerDay = more } },
                    )
                }
            }
            if let failure = onboarding.failure {
                FailureCard(failure: failure) {
                    Button("Desfazer") { onboarding.undoSearchChanges() }
                }
            }
        }
    }
}
