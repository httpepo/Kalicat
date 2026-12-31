import SwiftUI

struct SettingsView: View {
    let page: SettingsPage

    var body: some View {
        Text(page.title)
            .lettering(.headline)
            .foregroundStyle(.title)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .navigationTitle(page.title)
    }
}
