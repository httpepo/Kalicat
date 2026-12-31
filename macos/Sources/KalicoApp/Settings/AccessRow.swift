import SwiftUI

struct AccessRow<Control: View>: View {
    static var textMargin: CGFloat { 70 }

    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder let control: Control

    var body: some View {
        SettingRow(title: title, detail: detail) {
            Image(systemName: symbol)
                .symbolSize(15)
                .foregroundStyle(.accentText)
                .frame(width: 34, height: 34)
                .background(.raised, in: .rect(cornerRadius: 9))
                .accessibilityHidden(true)
        } control: {
            HStack(spacing: 12) {
                control
            }
            .buttonStyle(.pill(.secondary, .small))
        }
    }
}

struct StateLabel: View {
    enum Kind {
        case fine
        case missing
        case problem
    }

    let text: String
    let kind: Kind

    init(_ text: String, _ kind: Kind) {
        self.text = text
        self.kind = kind
    }

    var body: some View {
        HStack(spacing: 5) {
            if kind == .fine {
                Image(systemName: "checkmark")
                    .symbolSize(10, .bold)
                    .foregroundStyle(.accentText)
                    .accessibilityHidden(true)
            }
            Text(text)
                .lettering(.support)
                .foregroundStyle(ink)
        }
        .fixedSize()
    }

    private var ink: Ink {
        switch kind {
        case .fine: .textSecondary
        case .missing: .textMuted
        case .problem: .danger
        }
    }
}
