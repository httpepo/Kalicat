import KalicoCore
import SwiftUI

struct ActivitySection: View {
    let activity: [Activity]?
    let phrasing: Phrasing

    var body: some View {
        StatusSection(title: "Atividade") {
            if let activity, activity.isEmpty {
                QuietLine("Nenhuma atividade ainda.")
            }
            VStack(spacing: 0) {
                ForEach(activity ?? [], id: \.self) { entry in
                    ActivityRow(entry: entry, phrasing: phrasing)
                }
            }
        }
    }
}

private struct ActivityRow: View {
    let entry: Activity
    let phrasing: Phrasing
    @Environment(\.textScale) private var scale

    var body: some View {
        let line = 18 * scale
        HStack(alignment: .top, spacing: 10) {
            Text(phrasing.ago(entry.at))
                .lettering(.support)
                .monospacedDigit()
                .foregroundStyle(.textMuted)
                .fixedSize()
                .frame(width: 62 * scale, height: line, alignment: .leading)
            Image(systemName: entry.symbol)
                .symbolSize(13)
                .foregroundStyle(entry.ink)
                .frame(width: line, height: line)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(entry.text(phrasing))
                    .lettering(.body)
                    .foregroundStyle(.text)
                if let detail = entry.detail {
                    EngineMessage(detail)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 8)
        .readAsOneText()
    }
}

extension Activity {
    fileprivate var symbol: String {
        switch event {
        case .newJobs: "magnifyingglass"
        case .submitted: "paperplane"
        case .confirmed, .replied: "envelope"
        case .failed: "exclamationmark.triangle"
        case .review: "questionmark.circle"
        }
    }

    fileprivate var ink: Ink {
        switch event {
        case .replied(.interview, _), .replied(.offer, _): .accentText
        case .failed: .danger
        case .newJobs, .submitted, .confirmed, .review, .replied: .textMuted
        }
    }
}
