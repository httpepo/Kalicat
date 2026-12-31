import KalicoCore
import SwiftUI

struct SalaryField: View {
    @Binding var salary: SearchRules.Salary
    var height: CGFloat = 40
    @State private var text = ""
    @FocusState private var isFocused: Bool
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(spacing: 0) {
            Text(salary.symbol)
                .lettering(.body)
                .foregroundStyle(.textSecondary)
                .frame(minWidth: 34 * scale, alignment: .leading)
                .accessibilityHidden(true)
            TextField("Salário", text: $text, prompt: FieldPrompt("Sem mínimo").body)
                .lettering(.long)
                .monospacedDigit()
                .focused($isFocused)
                .accessibilityLabel("Salário mínimo por mês em \(salary.name)")
        }
        .fieldBox(height: height)
        .revealed(when: isFocused)
        .onChange(of: text) { old, new in
            guard let typed = MoneyText(new) else {
                text = old
                return
            }
            salary.amount = typed.amount
        }
        .onChange(of: salary.amount, initial: true) { showAmount() }
        .onChange(of: isFocused) { showAmount() }
    }

    private func showAmount() {
        if !isFocused || MoneyText(text)?.amount != salary.amount {
            text = MoneyText.text(salary.amount)
        }
    }
}
