import KalicoCore
import SwiftUI

struct SettingsView: View {
    let page: SettingsPage
    let model: KalicoModel
    @State private var settings: SettingsModel
    @State private var server: ModelConnection
    @State private var mail: MailConnection
    @Environment(AppDelegate.self) private var appDelegate
    @Environment(Toaster.self) private var toaster

    init(page: SettingsPage, model: KalicoModel) {
        self.page = page
        self.model = model
        settings = SettingsModel(engine: model.engine, home: model.home)
        server = ModelConnection(engine: model.engine)
        mail = MailConnection(engine: model.engine)
    }

    var body: some View {
        Group {
            switch page {
            case .general: GeneralPage(model: model)
            case .search: SearchPage(model: model)
            case .look: LookPage()
            case .model: ModelPage(model: model)
            case .access: AccessPage(model: model)
            case .accessibility: AccessibilityPage()
            case .updates: UpdatesPage(version: model.version, updates: model.updates)
            }
        }
        .navigationTitle(page.title)
        .environment(settings)
        .environment(server)
        .environment(mail)
        .onAppear { appDelegate.settings = settings }
        .task { await settings.followFile() }
        .onDisappear {
            Task { await finish() }
        }
    }

    private func finish() async {
        guard settings.hasUnsavedWork else { return }
        await settings.finish()
        if settings.refusal != nil {
            toaster.show(Toast(symbol: "exclamationmark.triangle", text: "A última mudança dos ajustes não foi salva."))
        }
    }
}
