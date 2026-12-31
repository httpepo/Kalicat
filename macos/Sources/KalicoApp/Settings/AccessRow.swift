import SwiftUI

struct AccessRow<Control: View>: View {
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

extension View {
    func underAccessText(top: CGFloat = 0, bottom: CGFloat = 12) -> some View {
        padding(EdgeInsets(top: top, leading: 70, bottom: bottom, trailing: 16))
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
