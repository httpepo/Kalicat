import SwiftUI

struct QuantityStepper: View {
    let title: String
    let text: String
    var width: CGFloat = 62
    var isLarge = false
    let lower: (() -> Void)?
    let raise: (() -> Void)?
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(spacing: isLarge ? 4 : 2) {
            button("Diminuir", "minus", lower)
            Text(text)
                .lettering(isLarge ? .reading : .name, .semibold)
                .monospacedDigit()
                .foregroundStyle(.title)
                .frame(minWidth: width * scale)
            button("Aumentar", "plus", raise)
        }
        .padding(.horizontal, isLarge ? 5 : 3)
        .frame(minHeight: (isLarge ? 40 : 32) * scale)
        .background { Capsule().fill(isLarge ? .card : .panel) }
        .overlay { Capsule().strokeBorder(.lineStrong) }
        .fixedSize()
        .accessibilityRepresentation {
            Stepper(title, onIncrement: raise, onDecrement: lower)
                .accessibilityValue(text)
        }
    }

    private func button(_ title: String, _ symbol: String, _ action: (() -> Void)?) -> some View {
        Button(title, systemImage: symbol) { action?() }
            .symbolSize(12, .semibold)
            .buttonStyle(.icon(size: isLarge ? 30 : 26))
            .buttonRepeatBehavior(.enabled)
            .disabled(action == nil)
    }
}
