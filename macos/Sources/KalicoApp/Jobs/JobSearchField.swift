import KalicoCore
import SwiftUI

struct JobSearchField: View {
    @Bindable var jobs: JobsModel
    @FocusState.Binding var focus: JobsFocus?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .symbolSize(12)
                .foregroundStyle(.textMuted)
                .accessibilityHidden(true)
            TextField("Buscar vagas", text: $jobs.search, prompt: FieldPrompt("Buscar empresa, cargo ou lugar").body)
                .lettering(.body)
                .focused($focus, equals: .search)
                .onSubmit(goToTheResults)
                .onKeyPress(.downArrow) {
                    goToTheResults()
                    return .handled
                }
                .onExitCommand {
                    jobs.search = ""
                    focus = .list
                }
                .accessibilityLabel("Buscar vagas")
            if !jobs.search.isEmpty {
                Button("Limpar a busca", systemImage: "xmark") { jobs.search = "" }
                    .symbolSize(9, .bold)
                    .buttonStyle(.icon(size: 20))
            }
        }
        .fieldBox()
        .padding(EdgeInsets(top: 0, leading: 12, bottom: 8, trailing: 4))
        .focusedSceneValue(\.jobsFocus, $focus)
    }

    private func goToTheResults() {
        if !jobs.rows.isEmpty {
            focus = .list
        }
    }
}

struct SearchJobsCommand: View {
    @FocusedValue(\.jobsFocus) private var focus

    var body: some View {
        Button("Buscar vagas") { focus?.wrappedValue = .search }
            .keyboardShortcut("f")
            .disabled(focus == nil)
    }
}

extension FocusedValues {
    @Entry var jobsFocus: FocusState<JobsFocus?>.Binding?
}
