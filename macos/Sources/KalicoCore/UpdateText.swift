import Foundation

extension Attention {
    public init(_ update: Update) {
        let version = update.version
        let (title, detail) = switch update.step {
        case .available: (UpdateAnswer.found(update).title, UpdateAnswer.found(update).message)
        case let .downloading(fraction):
            ("Baixando o Kalicat \(version)", fraction.formatted(.percent.precision(.fractionLength(0))))
        case .installing:
            ("Instalando o Kalicat \(version)", "O Kalicat confere a assinatura, troca o app e abre de novo.")
        case .installed: ("Kalicat \(version) está instalado", "Ele abre quando você sair desta versão.")
        case let .failed(error): ("Não foi possível instalar o Kalicat \(version)", error.explanation)
        }
        self.init(
            id: .update, severity: update.failure == nil ? .note : .problem, title: title, detail: detail,
            engineMessage: update.failure?.reason,
        )
    }
}

public struct UpdateSummary: Equatable, Sendable {
    public let title: String
    public let detail: String
    public var reason: String?
}

extension UpdateSummary {
    public init(update: Update?, latest: UpdateAnswer?, version: String) {
        if let update {
            let item = Attention(update)
            let detail = update.step == .available ? "Você tem a versão \(version)." : item.detail
            self.init(title: item.title, detail: detail, reason: item.engineMessage)
        } else if case let .failed(error) = latest {
            self.init(title: UpdateAnswer.failed(error).title, detail: error.explanation, reason: error.reason)
        } else if let latest {
            self.init(title: latest.title, detail: latest.message)
        } else {
            self.init(title: "Kalicat \(version)", detail: "Procure para saber se há uma versão mais nova.")
        }
    }
}

extension UpdateAnswer {
    public var title: String {
        switch self {
        case let .found(update): "Kalicat \(update.version) está disponível"
        case .upToDate: "O Kalicat está atualizado"
        case .nothingPublished: "Ainda não há uma versão para baixar"
        case .failed: "Não foi possível procurar atualizações"
        case .builtHere: "Este Kalicat não se atualiza sozinho"
        }
    }

    public var message: String {
        switch self {
        case let .found(update):
            if let command = update.channel.command {
                "Rode \(command) no Terminal. Depois, abra o Kalicat de novo."
            } else {
                "O Kalicat baixa e instala a nova versão, depois fecha e abre de novo."
            }
        case let .upToDate(version): "Você tem a versão \(version), a mais nova."
        case .nothingPublished: "Nenhuma versão do Kalicat foi publicada no GitHub até agora."
        case let .failed(error): "\(error.explanation)\n\n\(error.reason)"
        case .builtHere: "Esta cópia foi feita neste Mac. Só as versões publicadas no GitHub se atualizam sozinhas."
        }
    }
}

extension UpdateError {
    var explanation: String {
        switch step {
        case .check: "O GitHub não informou a versão mais nova. Confira sua conexão e tente de novo."
        case .download: "O download não terminou. Confira sua conexão e tente de novo."
        case .trust: "O arquivo baixado não é a versão assinada por quem fez este app. Nada foi instalado."
        case .prepare: "O arquivo baixado não abriu. Nada foi instalado."
        case .install: "O Kalicat não conseguiu trocar o app. Confira se ele está na pasta Aplicativos e tente de novo."
        }
    }
}
