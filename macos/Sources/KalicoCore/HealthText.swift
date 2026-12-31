import Foundation

extension Health {
    public var title: String {
        switch self {
        case .off: "O Kalicat está desligado"
        case .elsewhere: "O Kalicat está ligado em outra pasta"
        case .inAnotherApp: "O Kalicat está ligado em outro app"
        case let .failed(stopped):
            switch stopped.map(\.name) {
            case [.collect]: "A busca de vagas parou"
            case [.apply]: "Os envios pararam"
            default: "O Kalicat parou"
            }
        case .restarting: "O Kalicat está reiniciando"
        case .paused: "Os envios estão pausados"
        case .running: "O Kalicat está funcionando"
        }
    }

    public var label: String {
        switch self {
        case .off: "Desligado"
        case .elsewhere: "Em outra pasta"
        case .inAnotherApp: "Em outro app"
        case .failed: "Com erro"
        case .restarting: "Reiniciando"
        case .paused: "Envios pausados"
        case .running: "Funcionando"
        }
    }

    public func caption(_ status: EngineStatus) -> String {
        switch self {
        case .off: "Nada é enviado"
        case .elsewhere: "Usa outros dados"
        case .inAnotherApp: "Desligue e religue"
        case let .failed(stopped):
            switch stopped.map(\.name) {
            case [.collect]: "A busca parou"
            case [.apply]: "Os envios pararam"
            default: "Tudo parou"
            }
        case .restarting: "Volta em minutos"
        case .paused, .running: status.quotaText
        }
    }

    public var engineMessage: String? {
        guard case let .failed(stopped) = self else { return nil }
        return stopped.compactMap(\.error).first { !$0.isEmpty }
    }

    public func summary(_ status: EngineStatus, _ phrasing: Phrasing) -> String {
        switch self {
        case .off:
            "Ligue para buscar vagas e enviar currículos."
        case let .elsewhere(home):
            "Ele usa os dados de \(home.abbreviatedPath). Desligue e ligue de novo para usar os dados deste app."
        case let .inAnotherApp(app):
            "Quem busca e envia é \(app.abbreviatedPath). Desligue e ligue de novo para este app assumir."
        case let .failed(stopped):
            stopped.contains { $0.state == .off || $0.otherProgram != nil }
                ? "Desligue e ligue o Kalicat de novo."
                : "O Kalicat tenta de novo sozinho em alguns minutos."
        case .restarting:
            "Ele volta sozinho em alguns minutos."
        case .paused:
            "A busca de vagas continua. Nada é enviado até você retomar."
        case .running:
            "\(status.lastSearch(phrasing)) \(status.nextApplication(phrasing))"
        }
    }
}

extension EngineStatus {
    public var isSearching: Bool {
        cycle.map { $0.finishedAt == nil } ?? false
    }

    public var quotaText: String {
        "\(quota.submitted) \(quotaLimitText)"
    }

    public var quotaLimitText: String {
        "de \(Phrasing.count(quota.maxPerDay, "envio", "envios")) hoje"
    }

    public func pauseText(_ phrasing: Phrasing) -> String {
        pausedSince.map { "Pausados \(phrasing.ago($0))" } ?? ""
    }

    public var turnOnWarning: String {
        Health.turnOnWarning(applicationsPerDay: quota.maxPerDay)
    }

    func lastSearch(_ phrasing: Phrasing) -> String {
        guard let cycle else { return "A primeira busca ainda não começou." }
        guard let finishedAt = cycle.finishedAt else { return "Buscando vagas agora." }
        return "Última busca \(phrasing.ago(finishedAt))."
    }

    func nextApplication(_ phrasing: Phrasing) -> String {
        if let nextApplicationAt {
            "Próximo envio \(phrasing.around(nextApplicationAt))."
        } else if quota.submitted >= quota.maxPerDay {
            "O limite de envios de hoje foi atingido."
        } else if queue.isEmpty {
            "Nenhuma vaga para enviar agora."
        } else {
            "\(Phrasing.count(queue.count, "vaga", "vagas")) na fila de envio."
        }
    }
}

extension URL {
    public var abbreviatedPath: String {
        (path as NSString).abbreviatingWithTildeInPath
    }
}
