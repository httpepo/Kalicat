import KalicoCore
import SwiftUI

struct SearchRulesForm<Aside: View>: View {
    enum Look {
        case step
        case settings
    }

    let look: Look
    @Binding var rules: SearchRules
    @Binding var newTerm: String
    var advance: () -> Void = {}
    @ViewBuilder let aside: Aside
    @Environment(\.textScale) private var scale

    var body: some View {
        let gap = rules.gap(adding: newTerm)
        block("A vaga precisa falar de", note: "Uma dessas palavras já basta.") {
            TermsField(rules: $rules, newTerm: $newTerm, startsFocused: look == .step, advance: advance)
            gapNote(.terms, gap)
        }
        block("Onde") {
            PlacePills(places: $rules.places)
                .padding(look == .step ? 0 : 16)
            gapNote(.places, gap)
        }
        switch look {
        case .step:
            HStack(alignment: .top, spacing: 20) {
                LabeledBlock(title: "Salário mínimo por mês") {
                    LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: 2), spacing: 8) {
                        ForEach($rules.monthlySalary) { $salary in
                            SalaryField(salary: $salary)
                        }
                    }
                    .onSubmit(advance)
                }
                aside
            }
        case .settings:
            SettingGroup(
                title: "Salário mínimo por mês", note: "Uma vaga que não diz o salário não é descartada por isso.",
            ) {
                ForEach($rules.monthlySalary) { $salary in
                    SettingRow(title: "Em \(salary.name)") {
                        SalaryField(salary: $salary, height: 32)
                            .frame(width: 150 * scale)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func block(_ title: String, note: String? = nil, @ViewBuilder content: () -> some View) -> some View {
        switch look {
        case .step:
            LabeledBlock(title: title, content: content)
        case .settings:
            SettingGroup(title: title, note: note) {
                VStack(alignment: .leading, spacing: 0, content: content)
            }
        }
    }

    @ViewBuilder
    private func gapNote(_ kind: SearchRules.Gap, _ gap: SearchRules.Gap?) -> some View {
        if kind == gap {
            Text(kind.advice)
                .lettering(.support)
                .foregroundStyle(.danger)
                .padding(look == .step ? EdgeInsets() : EdgeInsets(top: kind == .terms ? 10 : 0, leading: 16, bottom: 12, trailing: 16))
        }
    }
}

extension SearchRulesForm where Aside == EmptyView {
    init(look: Look, rules: Binding<SearchRules>, newTerm: Binding<String>) {
        self.init(look: look, rules: rules, newTerm: newTerm) { EmptyView() }
    }
}
