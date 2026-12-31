import KalicoCore
import SwiftUI

struct TermsField: View {
    @Binding var rules: SearchRules
    @Binding var newTerm: String
    var startsFocused = false
    var hasEdge = true
    var advance: () -> Void = {}
    @FocusState private var isFocused: Bool
    @Environment(\.textScale) private var scale

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        WrappingRow(spacing: 7) {
            ForEach(rules.terms, id: \.self) { term in
                HStack(spacing: 6) {
                    Text(term)
                        .lettering(.body)
                        .foregroundStyle(.text)
                        .padding(.leading, 6)
                    Button("Remover \(term)", systemImage: "xmark") { remove(term) }
                        .symbolSize(9, .bold)
                        .buttonStyle(.icon(size: 20))
                }
                .chipShape(height: 28, margin: 6)
            }
            TextField("Palavra", text: $newTerm, prompt: FieldPrompt("Escreva e aperte Return").body)
                .textFieldStyle(.plain)
                .lettering(.body)
                .foregroundStyle(.text)
                .focused($isFocused)
                .padding(.horizontal, 6)
                .frame(minWidth: 130 * scale, idealWidth: 130 * scale, minHeight: 28 * scale)
                .fillsTheRow()
                .onSubmit(submit)
                .onExitCommand {
                    newTerm = ""
                    isFocused = false
                }
                .onKeyPress(keys: [.delete, "\u{7F}"], phases: .down) { _ in removeLast() }
                .accessibilityLabel("Adicionar palavra")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(minHeight: 44 * scale)
        .background(.card, in: shape)
        .overlay {
            if isFocused || hasEdge {
                shape.strokeBorder(isFocused ? .accentText : .lineStrong, lineWidth: isFocused ? 2 : 1)
            }
        }
        .contentShape(shape)
        .onTapGesture { isFocused = true }
        .revealed(when: isFocused)
        .onChange(of: isFocused) {
            if !isFocused {
                addTerm()
            }
        }
        .takesTheKeyboard { isFocused = startsFocused }
    }

    private func submit() {
        if newTerm.isEmpty {
            advance()
        } else {
            addTerm()
            isFocused = true
        }
    }

    private func addTerm() {
        rules.add(newTerm)
        newTerm = ""
    }

    private func remove(_ term: String) {
        rules.terms.removeAll { $0 == term }
    }

    private func removeLast() -> KeyPress.Result {
        guard newTerm.isEmpty, let last = rules.terms.last else { return .ignored }
        remove(last)
        return .handled
    }
}
