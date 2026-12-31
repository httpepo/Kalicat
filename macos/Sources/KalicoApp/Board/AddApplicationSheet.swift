import KalicoCore
import SwiftUI

struct AddApplicationSheet: View {
    let board: BoardModel
    @Environment(\.dismiss) private var dismiss
    @State private var application = NewApplication()
    @State private var refusal: EngineError?
    @State private var isAdding = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    TextField("Empresa", text: $application.company)
                    TextField("Vaga", text: $application.title)
                    TextField("Link", text: $application.link, prompt: Text("opcional"))
                    if !application.hasUsableLink {
                        Text("O link precisa começar com https:// ou http://.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                    DatePicker(
                        "Data do envio", selection: $application.appliedOn, in: ...Date.now,
                        displayedComponents: .date,
                    )
                    Picker("Etapa", selection: $application.column) {
                        ForEach(Board.Column.allCases) { column in
                            Text(column.title)
                        }
                    }
                } header: {
                    Text("Adicionar uma candidatura feita por fora")
                } footer: {
                    if let warning = board.cooldownWarning(from: application.appliedOn) {
                        Text(warning)
                    }
                }
                Section("Anotação") {
                    NoteEditor(text: $application.note)
                }
                if let refusal {
                    Section {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Não foi possível adicionar a candidatura")
                                .foregroundStyle(.red)
                            EngineMessage(refusal.explanation)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancelar", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Adicionar") { add() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!application.isComplete || isAdding)
            }
            .padding(20)
        }
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func add() {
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
