import KalicoCore
import SwiftUI

struct AddressRow: View {
    let title: String
    var detail: String?
    let address: String
    var example = ""
    let save: (String) -> Void
    @State private var text: String
    @State private var hasProblem = false
    @FocusState private var isFocused: Bool
    @Environment(\.textScale) private var scale

    init(
        title: String, detail: String? = nil, address: String, example: String = "", save: @escaping (String) -> Void,
    ) {
        self.title = title
        self.detail = detail
        self.address = address
        self.example = example
        self.save = save
        text = address
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingRow(title: title, detail: detail) {
                TextField(title, text: $text, prompt: FieldPrompt(example).body)
                    .accessibilityLabel(title)
                    .lettering(.support, isMonospaced: true)
                    .focused($isFocused)
                    .onSubmit(finish)
                    .onExitCommand {
                        text = address
                        isFocused = false
                    }
                    .fieldBox(height: 32, hasProblem: hasProblem)
                    .frame(width: 240 * scale)
            }
            if hasProblem {
                ProblemNote(title: "O endereço precisa começar com http:// ou https://.")
                    .padding(EdgeInsets(top: 0, leading: 16, bottom: 12, trailing: 16))
            }
        }
        .onChange(of: text) { hasProblem = false }
        .onChange(of: isFocused) {
            if !isFocused {
                finish()
            }
        }
        .onChange(of: address) {
            if !isFocused {
                text = address
            }
        }
        .onDisappear(perform: finish)
    }

    private func finish() {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard typed != address else { return }
        if EngineSettings.Model.isAddress(typed) {
            save(typed)
        } else {
            hasProblem = true
        }
    }
}
