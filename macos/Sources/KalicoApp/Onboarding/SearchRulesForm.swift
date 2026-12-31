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
    var payInUse = Binding<String?>.constant(nil)
    var refusal: SearchRulesModel.Refusal?
    var advance: () -> Void = {}
    @ViewBuilder let aside: Aside
    @Environment(\.textScale) private var scale

    var body: some View {
        block("A vaga precisa falar de", note: look == .settings ? "Uma dessas palavras já basta." : nil) {
            TermsField(
                rules: $rules, newTerm: $newTerm, startsFocused: look == .step, hasEdge: look == .step,
                advance: advance,
            )
            problem(.terms, \.terms)
                .padding(look == .step ? EdgeInsets() : EdgeInsets(top: 10, leading: 16, bottom: 12, trailing: 16))
        }
        block("Onde", note: rules.placesNote) {
            PlacePills(places: $rules.places)
                .padding(look == .step ? 0 : 16)
            problem(.places, \.places)
                .padding(look == .step ? EdgeInsets() : EdgeInsets(top: 0, leading: 16, bottom: 12, trailing: 16))
        }
        switch look {
        case .step:
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 20) {
                    salaries
                    aside
                }
                VStack(alignment: .leading, spacing: 26) {
                    salaries
                    aside
                }
            }
        case .settings:
            SettingGroup(
                title: "Salário mínimo por mês",
                note: "\(SearchRules.payNote) Uma vaga que não diz o salário não é descartada por isso.",
            ) {
                ForEach($rules.monthlySalary) { $salary in
                    VStack(alignment: .leading, spacing: 0) {
                        SettingRow(title: "Em \(salary.name)", detail: salary.note) {
                            SalaryField(salary: $salary, height: 32) { isInUse in
                                if isInUse {
                                    payInUse.wrappedValue = salary.id
                                } else if payInUse.wrappedValue == salary.id {
                                    payInUse.wrappedValue = nil
                                }
                            }
                            .frame(width: 150 * scale)
                        }
                        problem { $0.monthlySalary.first { $0.id == salary.id } }
                            .underRowText()
                    }
                }
            }
        }
    }

    private var salaries: some View {
        LabeledBlock(title: "Salário mínimo por mês", note: SearchRules.payNote) {
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(Array(stride(from: 0, to: rules.monthlySalary.count, by: 2)), id: \.self) { first in
                    GridRow {
                        ForEach($rules.monthlySalary[first...].prefix(2)) { $salary in
                            SalaryField(salary: $salary)
                                .frame(minWidth: 118 * scale, idealWidth: 118 * scale, maxWidth: .infinity)
                        }
                    }
                }
            }
            .onSubmit(advance)
        }
    }

    @ViewBuilder
    private func block(_ title: String, note: String? = nil, @ViewBuilder content: () -> some View) -> some View {
        switch look {
        case .step:
            LabeledBlock(title: title, note: note, content: content)
        case .settings:
            SettingGroup(title: title, note: note) {
                VStack(alignment: .leading, spacing: 0, content: content)
            }
        }
    }

    @ViewBuilder
    private func problem<Value: Equatable>(
        _ gap: SearchRules.Gap? = nil, _ part: (SearchRules) -> Value,
    ) -> some View {
        if let gap, gap == rules.gap(adding: newTerm) {
            ProblemNote(title: gap.advice)
        } else if let refusal, part(refusal.rules) != part(rules) {
            ProblemNote(title: "A mudança não foi salva.", reason: refusal.error.explanation)
        }
    }
}

extension SearchRulesForm where Aside == EmptyView {
    init(
        look: Look, rules: Binding<SearchRules>, newTerm: Binding<String>, payInUse: Binding<String?>,
        refusal: SearchRulesModel.Refusal?,
    ) {
        self.init(look: look, rules: rules, newTerm: newTerm, payInUse: payInUse, refusal: refusal) { EmptyView() }
    }
}
