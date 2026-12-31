import KalicoCore
import SwiftUI

struct NoteEditor: View {
    @Binding var text: String
    var onEnd: () -> Void = {}
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextEditor(text: $text)
                .font(.body)
                .scrollContentBackground(.hidden)
                .frame(height: 96)
                .accessibilityLabel("Anotação")
                .focused($isFocused)
                .onChange(of: isFocused) {
                    if !isFocused {
                        onEnd()
                    }
                }
            if let warning = BoardNote.warning(text) {
                Text(warning)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }
}
