import KalicoCore
import SwiftUI

struct SearchRulesForm<Aside: View>: View {
    @Binding var rules: SearchRules
    @Binding var newTerm: String
    let gap: SearchRules.Gap?
    let advance: () -> Void
    @ViewBuilder let aside: Aside

    var body: some View {
        LabeledBlock(title: "A vaga precisa falar de") {
            TermsField(rules: $rules, newTerm: $newTerm, takesTheKeyboard: true, advance: advance)
            if gap == .terms {
                GapNote(gap: .terms)
            }
        }
        LabeledBlock(title: "Onde") {
            PlacePills(places: $rules.places)
            if gap == .places {
                GapNote(gap: .places)
            }
        }
        HStack(alignment: .top, spacing: 20) {
            LabeledBlock(title: "Salário mínimo por mês") {
                LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: 2), spacing: 8) {
                    ForEach($rules.monthlySalary) { $salary in
                        SalaryField(salary: $salary)
                    }
                }
            }
            aside
        }
    }
}

struct GapNote: View {
    let gap: SearchRules.Gap

    var body: some View {
        Text(gap.advice)
            .lettering(.support)
            .foregroundStyle(.danger)
    }
}
