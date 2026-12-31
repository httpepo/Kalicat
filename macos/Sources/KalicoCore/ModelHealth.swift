import Foundation

public enum ModelHealth: Equatable, Sendable {
    case checking
    case ready
    case missing(model: String)
    case refused(hasKey: Bool)
    case silent
    case failed(EngineError)

    @MainActor
    public init(_ connection: ModelConnection, _ settings: EngineSettings.Model) {
        if let error = connection.error, !connection.isChecking {
            self = .failed(error)
        } else if let list = connection.list, !connection.isChecking {
            self = switch list.state {
            case .unreachable: .silent
            case .unauthorized: .refused(hasKey: settings.hasKey)
            case .ready: list.models.contains(settings.chatModel) ? .ready : .missing(model: settings.chatModel)
            }
        } else {
            self = .checking
        }
    }
}

extension ModelHealth {
    public var title: String {
        switch self {
        case .checking: "Falando com o oMLX…"
        case .ready: "oMLX conectado"
        case .missing: "Falta o modelo escolhido"
        case .refused(hasKey: true): "O oMLX recusou a chave"
        case .refused(hasKey: false): "O oMLX pede uma chave"
        case .silent: "O oMLX não respondeu"
        case .failed: "Não foi possível falar com o oMLX"
        }
    }

    public func detail(_ settings: EngineSettings.Model) -> String {
        switch self {
        case .checking, .ready: settings.place
        case let .missing(model): "Baixe o \(model) no oMLX ou escolha outro aqui embaixo."
        case .refused: "Copie a chave da tela Security do oMLX e guarde aqui embaixo, em Chave de acesso."
        case .silent: "Abra o oMLX. Se ele já está aberto, confira o endereço aqui embaixo."
        case let .failed(error): error.explanation
        }
    }
}

public struct ModelChoice: Equatable, Identifiable, Sendable {
    private static let memory = ["gemma-4-12B-it-oQ4e-mtp": "cerca de 8,5 GB de memória"]

    public let name: String
    public let detail: String

    public var id: String {
        name
    }

    public static func all(in list: ModelList?, chosen: String) -> [ModelChoice] {
        guard let list, list.state == .ready else {
            return [ModelChoice(name: chosen, detail: "Em uso. Os outros aparecem quando o oMLX responder.")]
        }
        let downloaded = list.models.filter { $0 == list.recommended } + list.models.filter { $0 != list.recommended }
        let choices = downloaded.map { name in
            ModelChoice(name: name, detail: name == list.recommended ? recommendation(of: name) : "Baixado no oMLX.")
        }
        guard !list.models.contains(chosen) else { return choices }
        return [ModelChoice(name: chosen, detail: "Não está no oMLX. Baixe de novo ou escolha outro.")] + choices
    }

    public static func note(on list: ModelList?, chosen: String) -> String {
        let note = """
        Aparecem aqui os modelos que você baixou no oMLX. O limite de memória e o tempo que o modelo fica carregado \
        se ajustam lá.
        """
        guard let list, list.state == .ready, !([chosen] + list.models).contains(list.recommended) else { return note }
        let memory = memory[list.recommended].map { ", que usa \($0)" } ?? ""
        return "\(note) O recomendado é o \(list.recommended)\(memory)."
    }

    private static func recommendation(of name: String) -> String {
        "Recomendado.\(memory[name].map { " Usa \($0)." } ?? "")"
    }
}

extension EngineSettings.Model {
    public static func isAddress(_ text: String) -> Bool {
        guard let address = URLComponents(string: text), let host = address.host else { return false }
        return ["http", "https"].contains(address.scheme?.lowercased()) && !host.isEmpty
    }

    public var place: String {
        guard let address = URLComponents(string: baseUrl), let host = address.host else { return baseUrl }
        return address.port.map { "\(host):\($0)" } ?? host
    }

    public var answerTime: String {
        timeoutSeconds.isMultiple(of: 60) ? "\(timeoutSeconds / 60) min" : "\(timeoutSeconds) s"
    }
}
