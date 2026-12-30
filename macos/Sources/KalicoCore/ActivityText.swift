extension Activity {
    public var detail: String? {
        switch event {
        case .newJobs, .submitted, .confirmed, .replied: nil
        case let .failed(posting), let .review(posting): posting.detail
        }
    }

    public func text(_ phrasing: Phrasing) -> String {
        switch event {
        case let .newJobs(count, sources):
            "\(Phrasing.count(count, "vaga nova", "vagas novas")) em \(phrasing.sites(sources))"
        case let .submitted(posting): "Currículo enviado para \(posting.company), \(posting.title)"
        case let .confirmed(posting): "\(posting.company) confirmou por e-mail que recebeu"
        case let .failed(posting): "Falhou: \(posting.company), \(posting.title)"
        case let .review(posting): "Espera sua decisão: \(posting.company), \(posting.title)"
        case let .replied(kind, posting): kind.said(by: posting.company)
        }
    }
}
