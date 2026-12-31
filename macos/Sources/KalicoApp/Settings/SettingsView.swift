import KalicoCore
import SwiftUI

struct SettingsView: View {
    let page: SettingsPage
    let model: KalicoModel
    @State private var settings: SettingsModel

    init(page: SettingsPage, model: KalicoModel) {
        self.page = page
        self.model = model
        settings = SettingsModel(engine: model.engine, home: model.home)
    }

    var body: some View {
        Group {
            switch page {
            case .general: GeneralPage(model: model)
            case .look: LookPage()
            case .model, .access, .accessibility, .updates: SettingsColumn(page: page) {}
            }
        }
        .navigationTitle(page.title)
        .environment(settings)
        .task { await settings.followFile() }
        .onDisappear {
            Task { await settings.finish() }
        }
    }
}
