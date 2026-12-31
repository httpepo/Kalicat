import KalicoCore
import SwiftUI

struct Headline {
    let symbol: String
    let color: Color
    let title: String
    let label: String
    let summary: String
    var engineMessage: String?
}

extension Headline {
    @MainActor
    init(_ model: KalicoModel, _ phrasing: Phrasing = Phrasing()) {
        if let error = model.statusError {
            self.init(
                symbol: "xmark.octagon.fill", color: .red, title: "Não foi possível ver o estado do Kalicat",
                label: "Com erro", summary: "O app tenta de novo sozinho.", engineMessage: error.explanation,
            )
        } else if let status = model.status, let health = model.health {
            self.init(
                symbol: health.symbol, color: health.color, title: health.title, label: health.label,
                summary: health.summary(status, phrasing), engineMessage: health.engineMessage,
            )
        } else {
            self.init(
                symbol: "ellipsis.circle.fill", color: .secondary, title: "Abrindo o Kalicat", label: "Abrindo",
                summary: "Isso leva alguns segundos.",
            )
        }
    }
}

extension Health {
    fileprivate var symbol: String {
        switch self {
        case .off: "power.circle.fill"
        case .elsewhere: "folder.circle.fill"
        case .failed: "exclamationmark.circle.fill"
        case .restarting: "arrow.clockwise.circle.fill"
        case .paused: "pause.circle.fill"
        case .running: "checkmark.circle.fill"
        }
    }

    fileprivate var color: Color {
        switch self {
        case .off: .secondary
        case .failed: .red
        case .elsewhere, .restarting, .paused: .orange
        case .running: .green
        }
    }
}
