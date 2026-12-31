import KalicoCore
import SwiftUI

struct NoteEditor: View {
    private static let lineHeight: CGFloat = 18
    private static let innerMargin: CGFloat = 5

    @Binding var text: String
    var lines = 3
    var onEnd: () -> Void = {}
    @FocusState private var isFocused: Bool
    @Environment(\.textScale) private var scale

    var body: some View {
        let warning = BoardNote.warning(text)
        VStack(alignment: .leading, spacing: 6) {
            TextEditor(text: $text)
                .lettering(.body)
                .scrollContentBackground(.hidden)
                .accessibilityLabel("Anotação")
                .padding(.horizontal, -Self.innerMargin)
                .frame(height: CGFloat(lines) * Self.lineHeight * scale)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        FieldPrompt("Escreva o que quiser lembrar")
                            .lettering(.body)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .padding(.vertical, 12)
                .fieldBox(hasProblem: warning != nil)
                .fixedSize(horizontal: false, vertical: true)
                .focused($isFocused)
                .onChange(of: isFocused) {
                    if !isFocused {
                        onEnd()
                    }
                }
            if let warning {
                Text(warning)
                    .lettering(.support)
                    .foregroundStyle(.danger)
            }
        }
    }
}
