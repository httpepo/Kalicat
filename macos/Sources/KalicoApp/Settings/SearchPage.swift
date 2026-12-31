import KalicoCore
import SwiftUI

struct SearchPage: View {
    let model: KalicoModel
    @State private var search: SearchRulesModel
    @State private var payInUse: String?
    @Environment(AppDelegate.self) private var appDelegate
    @Environment(Toaster.self) private var toaster

    init(model: KalicoModel) {
        self.model = model
        search = SearchRulesModel(engine: model.engine, home: model.home)
    }

    var body: some View {
        SettingsColumn(title: "Busca", lead: "O Kalicat descarta o que ficar fora disso antes de avaliar.") {
            if let error = search.error {
                UnreadableSettings(file: model.home.url(of: .profileRules), error: error) {
                    Task { await search.refresh() }
                }
            } else if search.isLoaded {
                SearchRulesForm(
                    look: .settings, rules: $search.draft, newTerm: $search.newTerm, payInUse: $payInUse,
                    refusal: search.refusal,
                )
            } else {
                SearchingLabel("Lendo os ajustes…")
                    .padding(.horizontal, 4)
            }
        }
        .task { await search.followFile() }
        .onAppear { appDelegate.search = search }
        .onChange(of: search.draft) { saveSoon() }
        .onChange(of: payInUse) { saveSoon() }
        .onChange(of: search.refusal) {
            if search.refusal?.rules == search.draft {
                search.discardChanges()
            }
        }
        .onDisappear {
            Task { await finish() }
        }
    }

    private func saveSoon() {
        if search.hasChanges, payInUse == nil {
            search.saveSoon()
        }
    }

    private func finish() async {
        await search.leave()
        if search.refusal != nil {
            toaster.show(Toast(symbol: "exclamationmark.triangle", text: "A última mudança da busca não foi salva."))
        }
    }
}
