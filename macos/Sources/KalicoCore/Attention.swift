import Foundation

public struct Attention: Equatable, Identifiable, Sendable {
    public enum Subject: Hashable, Sendable {
        case reply(Board.Card.ID)
        case setup
        case check(SetupCheck.Subject)
        case lastSearch
        case failedApplications
        case pausedSite(String)
        case review
        case update
        case refusedSources
        case failedSources
        case missingSkills
    }

    public enum Severity: Sendable {
        case news
        case problem
        case warning
        case notice
    }

    public enum Fix: Equatable, Sendable {
        case edit(ConfigFile)
        case openModelApp
        case openJobs(JobGroup)
        case openBoard(Board.Card.ID)
        case openResume(ResumeSection)
    }

    public let id: Subject
    public let severity: Severity
    public let title: String
    public let detail: String
    public var engineMessage: String?
    public var fix: Fix?
}

extension Attention {
    public static func items(
        setup: Result<[SetupCheck], EngineError>?,
        status: EngineStatus?,
        update: Update?,
        phrasing: Phrasing,
    ) -> [Attention] {
        var items = (status.map { replies($0, phrasing) } ?? []) + setupItems(setup)
            + (status.map { statusItems($0, phrasing) } ?? [])
        if let update {
            items.insert(Attention(update), at: items.firstIndex { $0.severity == .notice } ?? items.endIndex)
        }
        return items
    }

    private static func replies(_ status: EngineStatus, _ phrasing: Phrasing) -> [Attention] {
        status.replies.map { reply in
            Attention(
                id: .reply(reply.applicationId), severity: .news, title: reply.kind.said(by: reply.company),
                detail: "\(reply.title). O e-mail chegou \(phrasing.ago(reply.receivedAt)).",
                fix: .openBoard(reply.applicationId),
            )
        }
    }

    private static func setupItems(_ setup: Result<[SetupCheck], EngineError>?) -> [Attention] {
        switch setup {
        case nil:
            return []
        case let .failure(error):
            return [Attention(
                id: .setup, severity: .problem, title: "Não foi possível verificar a configuração",
                detail: "Tente verificar de novo.", engineMessage: error.explanation,
            )]
        case let .success(checks):
            let problems = checks.filter { $0.state == .problem }
            var seen = Set<SetupCheck.Subject>()
            return problems.map(\.subject).filter { seen.insert($0).inserted }.map { subject in
                let messages = problems.filter { $0.subject == subject }.map(\.detail)
                return setupItem(subject, message: messages.joined(separator: "\n"))
            }
        }
    }

    private static func setupItem(_ subject: SetupCheck.Subject, message: String) -> Attention {
        let (title, detail, fix): (String, String, Fix?) = switch subject {
        case .engine:
            ("Corrija os ajustes do Kalicat", "Sem ajustes válidos, o Kalicat não funciona.", .edit(.engine))
        case .profileRules:
            ("Corrija as regras de busca", "Sem regras válidas, a busca de vagas não funciona.",
             .edit(.profileRules))
        case .masterCV:
            ("Complete ou corrija o currículo", "Sem um currículo válido, nada é enviado.",
             .openResume(ResumeProblem.section(in: message) ?? .personal))
        case .qaMemory:
            ("Complete ou corrija as respostas prontas", "Elas preenchem os formulários. Sem elas, nada é enviado.",
             .edit(.qaMemory))
        case .model:
            ("A inteligência artificial não está pronta", "O Kalicat usa o oMLX para avaliar as vagas.", .openModelApp)
        case .mailbox:
            ("O e-mail do Kalicat não está pronto",
             "Ele envia candidaturas por e-mail e recebe os códigos dos formulários e as respostas das empresas.",
             .edit(.engine))
        case .typst:
            ("Falta o typst", "Ele monta o PDF do currículo. No Terminal, use brew install typst.", nil)
        case .pdftotext:
            ("Falta o pdftotext", "Ele confere o PDF do currículo. No Terminal, use brew install poppler.", nil)
        case .visa:
            ("Falta a lista de empresas que patrocinam visto", "Sem ela, o Kalicat pode perder vagas com visto.",
             nil)
        case .database:
            ("O histórico não abriu", "O Kalicat não consegue ler as vagas e os envios.", nil)
        case .data, .boards, .esco, .pandoc, .browser, .reranker:
            ("Uma verificação encontrou um problema", "O Kalicat pode não funcionar direito.", nil)
        }
        return Attention(
            id: .check(subject), severity: .problem, title: title, detail: detail, engineMessage: message, fix: fix,
        )
    }

    private static func statusItems(_ status: EngineStatus, _ phrasing: Phrasing) -> [Attention] {
        let urgent = [lastSearch(status), failedApplications(status, phrasing)].compactMap(\.self)
        let later = [review(status, phrasing), refusedSources(status, phrasing), failedSources(status, phrasing),
                     missingSkills(status, phrasing)].compactMap(\.self)
        return urgent + pausedSites(status, phrasing) + later
    }

    private static func lastSearch(_ status: EngineStatus) -> Attention? {
        guard let error = status.cycle?.error, !error.isEmpty else { return nil }
        let onlyRepliesFailed = error.hasPrefix("replies failed:")
        return Attention(
            id: .lastSearch, severity: .problem,
            title: onlyRepliesFailed ? "Não foi possível ler as respostas das empresas" : "A última busca teve um erro",
            detail: "O Kalicat tenta de novo na próxima busca.", engineMessage: error,
        )
    }

    private static func failedApplications(_ status: EngineStatus, _ phrasing: Phrasing) -> Attention? {
        guard !status.failed.isEmpty else { return nil }
        let unsent = status.failed.filter { !$0.afterSubmit }.map(\.job.company)
        let maybeSent = status.failed.filter(\.afterSubmit).map(\.job.company)
        var sentences: [String] = []
        if !unsent.isEmpty {
            sentences.append("Não chegou: \(phrasing.list(unsent)).")
        }
        if !maybeSent.isEmpty {
            sentences.append("Pode ter chegado: \(phrasing.list(maybeSent)).")
        }
        return Attention(
            id: .failedApplications, severity: .problem,
            title: Phrasing.count(status.failed.count, "candidatura falhou", "candidaturas falharam"),
            detail: sentences.joined(separator: " "), fix: .openJobs(.failed),
        )
    }

    private static func pausedSites(_ status: EngineStatus, _ phrasing: Phrasing) -> [Attention] {
        status.breakers.filter { $0.pausedAt != nil }.map { breaker in
            let failures = Phrasing.count(
                breaker.consecutiveFailures, "tentativa falhou", "tentativas seguidas falharam",
            )
            let retry = breaker.retryAt.flatMap { $0 > phrasing.now ? phrasing.around($0) : nil } ?? "no próximo envio"
            return Attention(
                id: .pausedSite(breaker.adapter), severity: .warning,
                title: "Envios pelo \(Phrasing.site(breaker.adapter)) em pausa",
                detail: "\(failures). O Kalicat tenta de novo \(retry).", engineMessage: breaker.lastError,
            )
        }
    }

    private static func review(_ status: EngineStatus, _ phrasing: Phrasing) -> Attention? {
        guard !status.review.isEmpty else { return nil }
        return Attention(
            id: .review, severity: .warning,
            title: Phrasing.count(status.review.count, "vaga espera sua decisão", "vagas esperam sua decisão"),
            detail: "\(phrasing.list(status.review.map(\.company))). A dúvida é sobre local, visto ou requisitos.",
            fix: .openJobs(.needsYou),
        )
    }

    private static func refusedSources(_ status: EngineStatus, _ phrasing: Phrasing) -> Attention? {
        let refused = status.sources.filter(\.wasRefused)
        guard !refused.isEmpty else { return nil }
        let names = phrasing.sites(refused.map(\.source))
        return Attention(
            id: .refusedSources, severity: .notice,
            title: refused.count == 1 ? "\(names) recusou pedidos" : "\(names) recusaram pedidos",
            detail: "Muitas buscas seguidas. O Kalicat espera e volta sozinho.",
        )
    }

    private static func failedSources(_ status: EngineStatus, _ phrasing: Phrasing) -> Attention? {
        let failed = status.sources.filter { $0.foundNothing && !$0.wasRefused }
        guard !failed.isEmpty else { return nil }
        return Attention(
            id: .failedSources, severity: .notice, title: "A busca falhou em \(phrasing.sites(failed.map(\.source)))",
            detail: "O Kalicat tenta de novo na próxima busca.",
            engineMessage: failed.count == 1 ? failed.first?.error : nil,
        )
    }

    private static func missingSkills(_ status: EngineStatus, _ phrasing: Phrasing) -> Attention? {
        guard let first = status.missingSkills.first else { return nil }
        let names = phrasing.list(status.missingSkills.map(\.name))
        let isOnly = status.missingSkills.count == 1
        return Attention(
            id: .missingSkills, severity: .notice,
            title: isOnly ? "Currículo: \(first.jobs) vagas pediram \(names)" : "Currículo: vagas pediram \(names)",
            detail: "Se você sabe, adicione nas habilidades e essas vagas voltam para avaliação.",
            fix: .openResume(.skills),
        )
    }
}

extension EngineStatus.SourceRun {
    var wasRefused: Bool {
        error.contains("429")
    }

    var foundNothing: Bool {
        !error.isEmpty && fetched == 0
    }
}
