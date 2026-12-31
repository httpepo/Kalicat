import SwiftUI

struct QuantityStepper: View {
    let title: String
    let text: String
    var width: CGFloat = 62
    let lower: (() -> Void)?
    let raise: (() -> Void)?
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(spacing: 2) {
            button("Diminuir", "minus", lower)
            Text(text)
                .lettering(.name)
                .monospacedDigit()
                .foregroundStyle(.title)
                .frame(minWidth: width * scale)
            button("Aumentar", "plus", raise)
        }
        .padding(.horizontal, 3)
        .frame(minHeight: 32 * scale)
        .background { Capsule().fill(.panel) }
        .overlay { Capsule().strokeBorder(.lineStrong) }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(text)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: raise?()
            case .decrement: lower?()
            @unknown default: break
            }
        }
    }

    private func button(_ title: String, _ symbol: String, _ action: (() -> Void)?) -> some View {
        Button(title, systemImage: symbol) { action?() }
            .symbolSize(12, .semibold)
            .buttonStyle(.icon(size: 26))
            .buttonRepeatBehavior(.enabled)
            .disabled(action == nil)
    }
}
