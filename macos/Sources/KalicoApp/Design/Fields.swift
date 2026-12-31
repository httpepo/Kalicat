import SwiftUI

extension View {
    func fieldBox(height: CGFloat = 36, hasProblem: Bool = false) -> some View {
        modifier(FieldBox(height: height, hasProblem: hasProblem))
    }
}

private struct FieldBox: ViewModifier {
    let height: CGFloat
    let hasProblem: Bool
    @FocusState private var isFocused: Bool
    @Environment(\.textScale) private var scale

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9)
        content
            .textFieldStyle(.plain)
            .foregroundStyle(.text)
            .focused($isFocused)
            .padding(.horizontal, 12)
            .frame(minHeight: height * scale)
            .background(hasProblem ? .dangerSoft : .card, in: shape)
            .overlay { shape.strokeBorder(edge, lineWidth: isFocused ? 2 : 1) }
            .contentShape(shape)
            .onTapGesture { isFocused = true }
    }

    private var edge: Ink {
        if isFocused {
            .accentText
        } else {
            hasProblem ? .danger : .lineStrong
        }
    }
}

struct FieldPrompt: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: Text {
        Text(text).foregroundStyle(.textMuted)
    }
}

struct CommandLineBox<Action: View>: View {
    let command: String
    var isLarge = false
    @ViewBuilder let action: Action
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(spacing: 8) {
            Text(command)
                .lettering(isLarge ? .body : .support, isMonospaced: true)
                .foregroundStyle(isLarge ? .text : .textMuted)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            action
        }
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .frame(minHeight: (isLarge ? 40 : 34) * scale)
        .background(.window, in: .rect(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(.line) }
    }
}
