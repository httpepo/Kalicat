import KalicoCore
import SwiftUI

struct AddressRow: View {
    let title: String
    var detail: String?
    let address: String
    var example = ""
    let change: (String) -> SettingChange
    @State private var text: String
    @State private var hasProblem = false
    @FocusState private var isFocused: Bool
    @Environment(SettingsModel.self) private var settings
    @Environment(\.textScale) private var scale

    init(
        title: String, detail: String? = nil, address: String, example: String = "",
        change: @escaping (String) -> SettingChange,
    ) {
        self.title = title
        self.detail = detail
        self.address = address
        self.example = example
        self.change = change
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
                    .underRowText()
            }
        }
        .onChange(of: text) {
            hasProblem = false
            settings.typed = isReady ? change(typed) : nil
        }
        .onChange(of: isFocused) {
            if !isFocused {
                finish()
            }
        }
        .onChange(of: address) { before, now in
            if !isFocused || text == before {
                text = now
            }
        }
        .onDisappear(perform: finish)
    }

    private var typed: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isReady: Bool {
        typed != address && EngineSettings.Model.isAddress(typed)
    }

    private func finish() {
        if isReady {
            settings.change(change(typed))
        } else {
            hasProblem = typed != address
        }
    }
}
