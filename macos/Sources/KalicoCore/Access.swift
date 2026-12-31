import ServiceManagement

public enum MailHealth: Equatable, Sendable {
    case unset
    case withoutPassword
    case untested
    case entering
    case connected
    case failed(EngineError)

    public init(_ state: MailConnection.State, _ settings: EngineSettings.Mail) {
        self = switch state {
        case .testing: .entering
        case .connected: .connected
        case let .failed(error): .failed(error)
        case .untested where !settings.isConfigured: .unset
        case .untested: settings.hasPassword ? .untested : .withoutPassword
        }
    }
}

extension MailHealth {
    public var label: String {
        switch self {
        case .unset: "Falta configurar"
        case .withoutPassword: "Falta a senha"
        case .untested: "Configurado"
        case .entering: "Entrando…"
        case .connected: "Conectado"
        case .failed: "Não entrou"
        }
    }
}

public enum BackgroundAccess: Equatable, Sendable {
    case allowed
    case blocked
    case off

    public init(_ agents: [SMAppService.Status]) {
        self = if agents.contains(.requiresApproval) {
            .blocked
        } else {
            agents.contains(.enabled) ? .allowed : .off
        }
    }

    public static func read(in userHome: URL) -> BackgroundAccess {
        BackgroundAccess(["collect", "apply"].map { agent in
            .init(at: userHome.appending(path: "Library/LaunchAgents/com.jobengine.\(agent).plist"))
        })
    }
}

extension SMAppService.Status {
    fileprivate init(at plist: URL) {
        self = SMAppService.statusForLegacyPlist(at: plist)
    }
}

extension BackgroundAccess {
    public var label: String {
        switch self {
        case .allowed: "Permitido"
        case .blocked: "Bloqueado"
        case .off: "Desligado"
        }
    }

    public var detail: String {
        switch self {
        case .allowed, .off: "O Kalicat continua a trabalhar com o app fechado."
        case .blocked: "O Mac não deixa o Kalicat trabalhar. Libere em Itens de Início, nos Ajustes do Mac."
        }
    }
}

extension EngineSettings.Browser {
    private static let usualName = "Google Chrome"

    public var path: String {
        chromePath.isEmpty ? found : chromePath
    }

    public var name: String {
        let parts = path.split(separator: "/")
        let app = parts.last { $0.hasSuffix(".app") }?.dropLast(4) ?? parts.last
        return app.map(String.init) ?? Self.usualName
    }
}

extension EngineSettings {
    public func missingSecrets(modelAsksForKey: Bool) -> String? {
        switch (model.hasKey || !modelAsksForKey, mail.hasPassword || !mail.isConfigured) {
        case (true, true): nil
        case (false, true): "Falta a chave do oMLX"
        case (true, false): "Falta a senha do e-mail"
        case (false, false): "Faltam a chave e a senha"
        }
    }
}

public struct Program: Equatable, Identifiable, Sendable {
    public enum State: Equatable, Sendable {
        case checking
        case installed
        case missing
        case unknown
    }

    public static let all = [
        Program(id: .typst, purpose: "Monta o PDF do currículo.", command: "brew install typst"),
        Program(id: .pdftotext, purpose: "Confere o PDF do currículo.", command: "brew install poppler"),
        Program(
            id: .pandoc, purpose: "Opcional. Cria o currículo em Word, para os poucos sites que recusam PDF.",
            command: "brew install pandoc", isOptional: true,
        ),
    ]

    public let id: SetupCheck.Subject
    public let purpose: String
    public let command: String
    public var isOptional = false

    public var name: String {
        id.rawValue
    }

    public func state(in setup: Result<[SetupCheck], EngineError>?) -> State {
        switch setup {
        case nil: .checking
        case .failure: .unknown
        case let .success(checks): checks.contains { $0.subject == id && $0.state == .ok } ? .installed : .missing
        }
    }

    public func label(_ state: State) -> String {
        switch state {
        case .checking: "Verificando…"
        case .installed: "Instalado"
        case .missing: isOptional ? "Não instalado" : "Falta instalar"
        case .unknown: "Não foi possível verificar"
        }
    }
}
