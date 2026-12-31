import KalicoCore

struct Headline {
    let mood: EyeMood
    let title: String
    let label: String
    let caption: String
    let summary: String
    var engineMessage: String?
}

extension Headline {
    @MainActor
    init(_ model: KalicoModel, _ phrasing: Phrasing = Phrasing()) {
        if let error = model.statusError {
            self.init(
                mood: .failed, title: "Não foi possível ver o estado do Kalicat", label: "Com erro",
                caption: "O app tenta de novo", summary: "O app tenta de novo sozinho.",
                engineMessage: error.explanation,
            )
        } else if let status = model.status, let health = model.health {
            let isSearching = health == .running && status.isSearching
            self.init(
                mood: isSearching ? .searching : health.mood, title: health.title,
                label: isSearching ? "Buscando vagas" : health.label, caption: health.caption(status),
                summary: health.summary(status, phrasing), engineMessage: health.engineMessage,
            )
        } else {
            self.init(
                mood: .searching, title: "Abrindo o Kalicat", label: "Abrindo", caption: "Só um instante",
                summary: "Isso leva alguns segundos.",
            )
        }
    }
}

extension Health {
    fileprivate var mood: EyeMood {
        switch self {
        case .off: .asleep
        case .elsewhere, .inAnotherApp: .elsewhere
        case .failed: .failed
        case .restarting: .restarting
        case .paused: .paused
        case .running: .working
        }
    }
}
