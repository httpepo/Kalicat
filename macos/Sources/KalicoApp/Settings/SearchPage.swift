import AppKit
import KalicoCore
import SwiftUI

struct SearchPage: View {
    let model: KalicoModel
    @State private var search: SearchRulesModel
    @State private var newTerm = ""
    @State private var refusal: EngineError?
    @Environment(\.textScale) private var scale

    init(model: KalicoModel) {
        self.model = model
        search = SearchRulesModel(engine: model.engine, home: model.home)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                header
                if let error = search.error {
                    unreadable(error)
                } else if search.isLoaded {
                    if let refusal {
                        CardPanel {
                            NoticeRow(
                                kind: .problem, symbol: "exclamationmark.triangle", title: "A mudança não foi salva",
                                detail: refusal.explanation, action: { EmptyView() },
                            )
                        }
                    }
                    SearchRulesForm(look: .settings, rules: $search.draft, newTerm: $newTerm)
                }
            }
            .frame(maxWidth: 652 * scale)
            .padding(EdgeInsets(top: 47, leading: 24, bottom: 60, trailing: 24))
            .frame(maxWidth: .infinity)
        }
        .task { await search.followFile() }
        .onChange(of: search.draft) {
            if search.hasChanges {
                refusal = nil
                search.saveSoon()
            }
        }
        .onChange(of: search.refusal) {
            if let refused = search.refusal {
                refusal = refused
                search.discardChanges()
            }
        }
        .onDisappear {
            search.draft.add(newTerm)
            Task { await search.save() }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Busca")
                .lettering(.headline)
                .foregroundStyle(.title)
                .accessibilityAddTraits(.isHeader)
            Text("O Kalicat descarta o que ficar fora disso antes de avaliar.")
                .lettering(.long)
                .foregroundStyle(.textSecondary)
        }
        .padding(.horizontal, 4)
    }

    private func unreadable(_ error: EngineError) -> some View {
        let isBroken = if case .failed = error { true } else { false }
        return CardPanel {
            NoticeRow(
                kind: .problem, symbol: "exclamationmark.triangle", title: "As regras de busca não abriram",
                detail: isBroken
                    ? "O arquivo profile_rules.yaml tem um erro. Corrija para voltar a mudar a busca aqui."
                    : error.explanation,
            ) {
                if isBroken {
                    EngineMessage(error.explanation)
                }
            } action: {
                if isBroken {
                    Button("Abrir o arquivo", action: openFile)
                } else {
                    Button("Tentar de novo") {
                        Task { await search.refresh() }
                    }
                }
            }
        }
    }

    private func openFile() {
        let file = model.home.url(of: .profileRules)
        if !NSWorkspace.shared.open(file) {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        }
    }
}
