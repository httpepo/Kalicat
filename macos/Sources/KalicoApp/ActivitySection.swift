import KalicoCore
import SwiftUI

struct ActivitySection: View {
    let activity: [Activity]
    let phrasing: Phrasing

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Atividade")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
                .padding(.bottom, 8)
            if activity.isEmpty {
                Text("Nenhuma atividade ainda.")
                    .foregroundStyle(.secondary)
            }
            ForEach(activity, id: \.self) { entry in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(phrasing.ago(entry.at))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 74, alignment: .leading)
                    Image(systemName: entry.symbol)
                        .foregroundStyle(.secondary)
                        .frame(width: 18)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.text(phrasing))
                        if let detail = entry.detail {
                            EngineMessage(detail)
                        }
                    }
                    Spacer()
                }
                .padding(.vertical, 7)
                .readAsOneText()
                Divider()
            }
        }
    }
}

extension Activity {
    fileprivate var symbol: String {
        switch event {
        case .newJobs: "magnifyingglass"
        case .submitted: "paperplane"
        case .confirmed: "envelope.badge"
        case .failed: "exclamationmark.triangle"
        case .review: "questionmark.circle"
        case .replied: "envelope"
        }
    }
}
