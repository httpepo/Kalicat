import KalicoCore
import SwiftUI

struct StatusView: View {
    let model: KalicoModel

    var body: some View {
        let phrasing = Phrasing()
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HealthCard(model: model, headline: Headline(model, phrasing))
                AttentionSection(model: model, phrasing: phrasing)
                ActivitySection(activity: model.status?.activity ?? [], phrasing: phrasing)
            }
            .padding(20)
        }
        .navigationTitle("Status")
        .navigationSubtitle(model.status?.quotaText ?? "")
    }
}
