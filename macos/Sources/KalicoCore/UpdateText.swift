import Foundation

extension Attention {
    public init(_ update: Update) {
        let version = update.version
        let (title, detail) = switch update.step {
        case .available: (UpdateAnswer.found(version).title, UpdateAnswer.found(version).message)
        case let .downloading(fraction):
            ("Baixando o Kalicat \(version)", fraction.formatted(.percent.precision(.fractionLength(0))))
        case .installing:
            ("Instalando o Kalicat \(version)", "O Kalicat confere a assinatura, troca o app e abre de novo.")
        case .installed: ("Kalicat \(version) está instalado", "Ele abre quando você sair desta versão.")
        case let .failed(error): ("Não foi possível instalar o Kalicat \(version)", error.explanation)
        }
        self.init(
            id: .update, severity: update.failure == nil ? .notice : .warning, title: title, detail: detail,
            engineMessage: update.failure?.reason,
        )
    }
}

extension UpdateAnswer {
    public var title: String {
        switch self {
        case let .found(version): "Kalicat \(version) está disponível"
        case .upToDate: "O Kalicat está atualizado"
        case .nothingPublished: "Ainda não há uma versão para baixar"
        case .failed: "Não foi possível procurar atualizações"
        case .builtHere: "Este Kalicat não se atualiza sozinho"
        }
    }

    public var message: String {
        switch self {
        case .found: "O Kalicat baixa e instala a nova versão, depois fecha e abre de novo."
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
