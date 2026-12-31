import Foundation

public struct OnboardingSummary: Equatable, Sendable {
    public struct Row: Equatable, Identifiable, Sendable {
        public let name: String
        public let text: String
        public var advice: String?
        var stopsKalicat = false

        public var id: String {
            name
        }
    }

    public let rows: [Row]
    public let promise: String

    public var canTurnOn: Bool {
        !rows.contains(where: \.stopsKalicat)
    }

    public var needsResume: Bool {
        rows.contains { $0.name == Row.resume && $0.stopsKalicat }
    }
}

extension OnboardingAnswers {
    public func summary(_ checks: Checks) -> OnboardingSummary {
        let problems = Set((try? checks.get())?.filter { $0.state == .problem }.map(\.subject) ?? [])
        let rows = [
            resumeRow(problems), answersRow(problems), modelRow, mailRow, searchRow, toolsRow(problems),
            filesRow(problems), checksRow(checks),
        ]
        let limit = Phrasing.count(applicationsPerDay, "currículo", "currículos")
        return OnboardingSummary(
            rows: rows.compactMap(\.self),
            promise: "Ele vai buscar vagas a cada hora e enviar até \(limit) por dia, mesmo com o app fechado.",
        )
    }
}

extension OnboardingSummary.Row {
    fileprivate static let resume = "Currículo"
    fileprivate static let examples = "Com os exemplos, para preencher"
}

extension OnboardingAnswers {
    private typealias Row = OnboardingSummary.Row

    private func resumeRow(_ problems: Set<SetupCheck.Subject>) -> Row {
        let isIncomplete = problems.contains(.masterCV)
        return switch origin {
        case .examples:
            Row(name: Row.resume, text: Row.examples, advice: "Preencha na tela Currículo.", stopsKalicat: isIncomplete)
        case let .folder(folder):
            Row(
                name: Row.resume,
                text: owner.map { "\($0), copiado de \(folder.abbreviatedPath)" }
                    ?? "Copiado de \(folder.abbreviatedPath)",
                advice: isIncomplete ? "Falta corrigir. Abra a tela Currículo." : nil, stopsKalicat: isIncomplete,
            )
        }
    }

    private func answersRow(_ problems: Set<SetupCheck.Subject>) -> Row? {
        guard problems.contains(.qaMemory) else { return nil }
        return Row(
            name: "Respostas", text: origin == .examples ? Row.examples : "Falta preencher",
            advice: "Elas preenchem os formulários. No Status, use Editar respostas.", stopsKalicat: true,
        )
    }

    private var modelRow: Row {
        let (text, advice): (String, String?) = switch (server, keyState, model) {
        case (_, _, .ready): ("\(modelName.shortModelName), no oMLX", nil)
        case (.failed, _, _): ("Não foi possível falar com o oMLX", "Confira em Configurações, Modelo de IA.")
        case (.closed, _, _): ("Falta abrir o oMLX", "Abra o oMLX e confira em Configurações, Modelo de IA.")
        case (_, .refused, _): ("O oMLX recusou a chave", "Troque em Configurações, Modelo de IA.")
        case (_, .missing, _), (_, .failed, _): ("Falta a chave do oMLX", "Guarde em Configurações, Modelo de IA.")
        case (_, _, .looking): ("Procurando no oMLX…", nil)
        case (_, _, .missing): ("Falta o modelo", "Baixe no oMLX e confira em Configurações, Modelo de IA.")
        }
        return Row(name: "IA", text: text, advice: advice, stopsKalicat: model != .ready)
    }

    private var mailRow: Row {
        let text = switch mailState {
        case let .connected(account): account.address
        case .testing: "Testando a senha…"
        case .failed: "Não entrou na caixa de entrada"
        case .untested: address.isBlank ? "Falta o endereço" : "Falta testar a senha"
        }
        let isConnected = if case .connected = mailState { true } else { false }
        return Row(
            name: "E-mail", text: text,
            advice: isConnected
                ? nil : "Sem ele, vagas do Greenhouse e por e-mail esperam. Termine em Configurações, Acessos.",
        )
    }

    private var searchRow: Row {
        let places = search.draft.places.filter(\.isOn)
        let place = places.count == 1 ? places[0].title : "\(places.count) lugares"
        return Row(name: "Vagas", text: "\(search.draft.terms.joined(separator: ", ")). \(place)")
    }

    private func toolsRow(_ problems: Set<SetupCheck.Subject>) -> Row? {
        let missing = [(SetupCheck.Subject.typst, "typst"), (.pdftotext, "poppler")].filter { problems.contains($0.0) }
        guard !missing.isEmpty else { return nil }
        let names = missing.map(\.0.rawValue).joined(separator: " e o ")
        let packages = missing.map(\.1).joined(separator: " ")
        return Row(
            name: "Programas", text: "\(missing.count == 1 ? "Falta" : "Faltam") o \(names)",
            advice: "Sem isso, não há PDF do currículo. No Terminal, use brew install \(packages).",
            stopsKalicat: true,
        )
    }

    private func filesRow(_ problems: Set<SetupCheck.Subject>) -> Row? {
        guard !problems.isDisjoint(with: [.engine, .profileRules, .data, .database]) else { return nil }
        return Row(name: "Arquivos", text: "Um arquivo tem um erro", advice: "Veja qual no Status.", stopsKalicat: true)
    }

    private func checksRow(_ checks: Checks) -> Row? {
        guard case let .failure(error) = checks else { return nil }
        return Row(
            name: "Verificação", text: "Não foi possível verificar", advice: error.explanation, stopsKalicat: true,
        )
    }
}

extension String {
    fileprivate var shortModelName: Substring {
        prefixMatch(of: /.+?\d[bB](?![A-Za-z0-9])/)?.output ?? self[...]
    }
}

extension OnboardingModel.Failure {
    public var title: String {
        switch moment {
        case .choosing: "Escolha outra pasta"
        case .copying: "Não foi possível copiar os dados"
        case .reading: "Um arquivo dos seus dados tem um erro"
        case .saving: "Não foi possível guardar suas escolhas"
        case .turningOn: "Não foi possível ligar o Kalicat"
        }
    }
}
