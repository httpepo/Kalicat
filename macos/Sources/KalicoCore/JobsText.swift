extension JobGroup {
    public var title: String {
        switch self {
        case .needsYou: "Precisa de você"
        case .queue: "Na fila"
        case .failed: "Falharam"
        case .unfit: "Não combinaram"
        case .out: "Fora das regras"
        }
    }

    public var emptyTitle: String {
        switch self {
        case .needsYou: "Nada precisa de você"
        case .queue: "Nenhuma vaga na fila"
        case .failed: "Nenhum envio falhou"
        case .unfit: "Nenhuma vaga recusada pelo currículo"
        case .out: "Nenhuma vaga fora das regras"
        }
    }

    public var emptyText: String {
        switch self {
        case .needsYou: "Vagas com uma dúvida ou um formulário que só você resolve aparecem aqui."
        case .queue: "Vagas novas esperam a avaliação aqui. As que combinam com seu currículo ficam até o envio."
        case .failed: "Quando um envio dá erro, a vaga aparece aqui com o motivo."
        case .unfit: "Vagas dos últimos \(JobsReport.days) dias que pedem o que seu currículo não tem aparecem aqui."
        case .out: "Vagas dos últimos \(JobsReport.days) dias recusadas pelas suas regras aparecem aqui."
        }
    }
}

extension JobsModel {
    private static let longestQuote = 40

    public var emptyTitle: String {
        guard isSearching else { return group.emptyTitle }
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let quote = text.count > Self.longestQuote ? text.prefix(Self.longestQuote) + "…" : text
        return "Nenhuma vaga com “\(quote)”"
    }

    public var emptyText: String {
        isSearching
            ? "A busca olha a empresa, o cargo e o lugar das vagas dos últimos \(JobsReport.days) dias."
            : group.emptyText
    }
}

extension JobSection {
    public var title: String {
        switch self {
        case .needsDecision: "Esperam sua decisão"
        case .needsYourHands: "Só você consegue enviar"
        case .willBeSent: "Vão ser enviadas"
        case .willBeCompared: "Esperam a avaliação"
        case .didNotArrive: "Não chegaram"
        case .mayHaveArrived: "Podem ter chegado"
        case .unfit: "Recusadas pelo currículo"
        case .outsideRules: "Fora das suas regras"
        case .hasYourResume: "Já têm seu currículo"
        case .closed: "Fechadas"
        }
    }
}

extension JobStatus {
    var why: String {
        switch self {
        case .new: "Ainda vai ser avaliada"
        case .queued: "Vai ser enviada"
        case .reviewGeo: "Dúvida de local ou visto"
        case .gapPartial: "Falta um requisito"
        case .skippedTextareas: "Pede respostas escritas"
        case .skippedLowConfidence: "Falta uma resposta pronta"
        case .skippedDomain: "Só dá para enviar à mão"
        case .skippedCaptcha: "Pediu captcha ou código SMS"
        case .skippedLogin: "Pede uma conta no site"
        case .skippedMedia: "Pede vídeo ou teste"
        case .skippedFormat: "Pede outro arquivo"
        case .failed: "O envio deu erro"
        case .rejected: "Não combina com o currículo"
        case .skippedRules: "Não passou nas suas regras"
        case .skippedCooldown: "A empresa já tem seu currículo"
        case .skippedClosed: "A vaga já fechou"
        }
    }
}

extension FoundJob {
    public var why: String {
        afterSubmit ? "Pode ter chegado à empresa" : status.why
    }

    public func hint(_ pace: EngineSettings.Application?) -> String? {
        switch status {
        case .reviewGeo: "Na fila, seu currículo vai mesmo com essa dúvida."
        case .gapPartial: "Na fila, seu currículo vai mesmo sem esse requisito."
        case .skippedTextareas, .skippedLowConfidence: "Responda no site da vaga e depois marque que se candidatou."
        case .skippedDomain, .skippedCaptcha, .skippedLogin, .skippedMedia, .skippedFormat:
            "Envie pelo site da vaga e depois marque que se candidatou."
        case .queued: "O Kalicat envia uma por vez, com \(pace?.interval ?? "um intervalo") entre elas."
        case .failed where afterSubmit: "Confira seu e-mail antes de mandar de novo."
        case .failed: "Na fila, o Kalicat tenta de novo."
        case .rejected: "Se você sabe, adicione ao currículo e mande avaliar de novo."
        case .skippedRules where actions.contains(.requeue):
            "Se suas regras agora aceitam esta vaga, mande para a fila."
        case .new, .skippedRules, .skippedCooldown, .skippedClosed: nil
        }
    }
}

extension EngineSettings.Application {
    fileprivate var interval: String {
        let most = Phrasing.count(maxIntervalMinutes, "minuto", "minutos")
        return minIntervalMinutes < maxIntervalMinutes ? "\(minIntervalMinutes) a \(most)" : most
    }
}

extension [FoundJob] {
    public var title: String {
        Phrasing.count(count, "vaga escolhida", "vagas escolhidas")
    }

    public func names(_ phrasing: Phrasing) -> String {
        phrasing.list(map(\.company))
    }

    public var hint: String {
        let accepting = count { $0.actions.contains(.requeue) }
        let reach = accepting > 0 && accepting < count
            ? "Só \(Phrasing.count(accepting, "dessas vagas pode", "dessas vagas podem")) ir para a fila."
            : "O que você fizer vale para todas."
        return count > Self.mostOpened ? "\(reach) Para abrir, escolha até \(Self.mostOpened)." : reach
    }
}

extension JobAction {
    public func title(in group: JobGroup) -> String {
        switch self {
        case .requeue: group == .unfit ? "Avaliar de novo" : "Mandar para a fila"
        case .markApplied: "Já me candidatei"
        }
    }
}

extension JobCommand {
    private var isReevaluation: Bool {
        jobs.allSatisfy { $0.group == .unfit }
    }

    private var count: String {
        Phrasing.count(jobs.count, "vaga", "vagas")
    }

    public var title: String {
        action.title(in: isReevaluation ? .unfit : .queue)
    }

    private var subject: String {
        jobs.count == 1 ? jobs[0].company : count
    }

    public var progress: String {
        switch action {
        case .requeue: "Mandando \(subject) para \(isReevaluation ? "avaliação" : "a fila")…"
        case .markApplied: "Marcando \(subject)…"
        }
    }

    public var done: String {
        let (one, many) = switch action {
        case .requeue:
            isReevaluation
                ? ("vai ser avaliada de novo", "vão ser avaliadas de novo")
                : ("foi para a fila", "foram para a fila")
        case .markApplied: ("saiu da lista", "saíram da lista")
        }
        return "\(subject) \(jobs.count == 1 ? one : many)."
    }

    public var question: String {
        switch (action, jobs.count) {
        case (.requeue, 1): "Enviar de novo para \(jobs[0].company)?"
        case (.requeue, _): "Mandar \(count) para a fila?"
        case (.markApplied, 1): "Você já se candidatou a esta vaga?"
        case (.markApplied, _): "Você já se candidatou a estas \(count)?"
        }
    }

    public func warning(cooldownDays: Int, _ phrasing: Phrasing) -> String {
        switch action {
        case .requeue:
            let companies = jobs.filter(\.afterSubmit).map(\.company)
            let mayHaveArrived = companies.count == 1
                ? "A candidatura para \(phrasing.list(companies)) pode ter chegado."
                : "As candidaturas para \(phrasing.list(companies)) podem ter chegado."
            return "\(mayHaveArrived) Confira seu e-mail antes, para não enviar o currículo duas vezes."
        case .markApplied:
            let companies = phrasing.list(jobs.map(\.company))
            let leaves = jobs.count == 1 ? "A vaga sai desta lista." : "As vagas saem desta lista."
            return "O Kalicat não vai enviar currículo para \(companies) nos próximos \(cooldownDays) dias. \(leaves)"
        }
    }

    fileprivate var whatFailed: String {
        switch action {
        case .requeue: isReevaluation ? "mandar para avaliação" : "mandar para a fila"
        case .markApplied: "marcar"
        }
    }

    fileprivate func refused(_ refusals: Int) -> String {
        let (one, many) = switch action {
        case .requeue:
            isReevaluation
                ? ("não voltou para avaliação", "não voltaram para avaliação")
                : ("não foi para a fila", "não foram para a fila")
        case .markApplied: ("não foi marcada", "não foram marcadas")
        }
        guard jobs.count > 1 else { return "A vaga \(one)" }
        return Phrasing.count(refusals, "de \(count) \(one)", "de \(count) \(many)")
    }
}

public struct JobsFailure: Equatable, Sendable {
    public let title: String
    public let message: String
}

extension JobsFailure {
    private static let mostListed = 5
    private static let longestReason = 160

    init?(_ command: JobCommand, _ outcome: Result<[JobResult], EngineError>, _ phrasing: Phrasing) {
        switch outcome {
        case let .failure(error):
            self.init(title: "Não foi possível \(command.whatFailed)", message: error.explanation)
        case let .success(results):
            let refusals = zip(command.jobs, results).compactMap { job, result in
                result.refusal(of: job, phrasing).map { "\(job.company), \(job.title): \(Self.cut($0))" }
            }
            guard !refusals.isEmpty else { return nil }
            let unlisted = refusals.count - Self.mostListed
            let lines = refusals.prefix(Self.mostListed) + (unlisted > 0 ? ["E mais \(unlisted)."] : [])
            self.init(title: command.refused(refusals.count), message: lines.joined(separator: "\n"))
        }
    }

    private static func cut(_ reason: String) -> String {
        reason.count > longestReason ? reason.prefix(longestReason) + "…" : reason
    }
}

extension JobResult {
    fileprivate func refusal(of job: FoundJob, _ phrasing: Phrasing) -> String? {
        guard error.isEmpty else { return error }
        guard status == JobStatus.skippedRules.rawValue else { return nil }
        var refused = job
        refused.status = .skippedRules
        refused.reason = detail
        return refused.explanation(nil, cooldownDays: 0, phrasing)
    }
}
