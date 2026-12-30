public enum ReplyKind: String, Decodable, Sendable {
    case interview
    case offer
    case rejection

    public var title: String {
        switch self {
        case .interview: "Quer conversar"
        case .offer: "Fez uma proposta"
        case .rejection: "Recusou"
        }
    }

    func said(by company: String) -> String {
        switch self {
        case .interview: "\(company) quer conversar com você"
        case .offer: "\(company) fez uma proposta"
        case .rejection: "\(company) recusou a candidatura"
        }
    }
}
