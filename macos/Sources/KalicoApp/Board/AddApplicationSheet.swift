import KalicoCore
import SwiftUI

struct AddApplicationSheet: View {
    let board: BoardModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.textScale) private var scale
    @FocusState private var isTypingLink: Bool
    @State private var application = NewApplication()
    @State private var refusal: EngineError?
    @State private var isAdding = false

    var body: some View {
        Dialog(
            title: "Adicionar uma candidatura feita por fora",
            message: board.cooldownWarning(from: application.appliedOn), width: 440,
        ) {
            BoardField(title: "Empresa") {
                entry("Empresa", $application.company)
                    .fieldBox()
            }
            BoardField(title: "Vaga") {
                entry("Vaga", $application.title)
                    .fieldBox()
            }
            linkAndDay
            BoardField(title: "Etapa") {
                StagePicker(stage: $application.column)
            }
            BoardField(title: "Anotação") {
                NoteEditor(text: $application.note, lines: 2)
            }
            if let refusal {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Não foi possível adicionar a candidatura")
                        .lettering(.name)
                        .foregroundStyle(.danger)
                    EngineMessage(refusal.explanation)
                }
            }
        } buttons: {
            Button("Cancelar", role: .cancel) { dismiss() }
                .buttonStyle(.pill())
                .keyboardShortcut(.cancelAction)
            Button("Adicionar") { add() }
                .buttonStyle(.pill(.primary))
                .keyboardShortcut(.defaultAction)
                .disabled(!canAdd)
        }
        .onSubmit(add)
    }

    private var canAdd: Bool {
        application.isComplete && !isAdding
    }

    private var linkAndDay: some View {
        let problem = application.linkProblem(isTyping: isTypingLink)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 12) {
                BoardField(title: "Link") {
                    entry("Link", $application.link, prompt: "opcional")
                        .fieldBox(hasProblem: problem != nil)
                        .focused($isTypingLink)
                }
                BoardField(title: "Data do envio") {
                    PastDayField(day: $application.appliedOn)
                        .accessibilityLabel("Data do envio")
                        .fixedSize()
                        .padding(.leading, -4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fieldBox()
                }
                .frame(width: 132 * scale)
            }
            if let problem {
                Text(problem)
                    .lettering(.support)
                    .foregroundStyle(.danger)
            }
        }
    }

    private func entry(_ title: String, _ text: Binding<String>, prompt: String = "") -> some View {
        TextField(title, text: text, prompt: FieldPrompt(prompt).body)
            .lettering(.body)
            .accessibilityLabel(title)
    }

    private func add() {
        guard canAdd else { return }
        isAdding = true
        refusal = nil
        Task {
            do throws(EngineError) {
                try await board.add(application)
                dismiss()
            } catch {
                refusal = error
            }
            isAdding = false
        }
    }
}
