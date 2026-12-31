import KalicoCore
import SwiftUI

struct SearchStep: View {
    private static let mostPerDay = 40

    let onboarding: OnboardingModel
    @Bindable var answers: OnboardingAnswers

    var body: some View {
        @Bindable var search = answers.search
        StepPage(
            title: "O que você procura?", text: "O Kalicat descarta o que ficar fora disso antes de avaliar.",
        ) {
            SearchRulesForm(
                rules: $search.draft, newTerm: $answers.newTerm, gap: answers.searchGap, advance: onboarding.next,
            ) {
                LabeledBlock(title: "Envios por dia") {
                    QuantityStepper(
                        title: "Envios por dia", text: answers.applicationsPerDay.formatted(), width: 30, isLarge: true,
                        lower: perDay > 1 ? { answers.applicationsPerDay -= 1 } : nil,
                        raise: perDay < Self.mostPerDay ? { answers.applicationsPerDay += 1 } : nil,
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

    private var perDay: Int {
        answers.applicationsPerDay
    }
}
