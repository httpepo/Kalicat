public enum ResumeSection: String, CaseIterable, Identifiable, Sendable {
    case personal
    case summary
    case skills
    case experience
    case projects
    case education
    case awards
    case volunteering
    case languages
    case certifications

    public var id: Self {
        self
    }

    public var title: String {
        switch self {
        case .personal: "Dados pessoais"
        case .summary: "Resumo e títulos"
        case .skills: "Habilidades"
        case .experience: "Experiência"
        case .projects: "Projetos"
        case .education: "Formação"
        case .awards: "Prêmios"
        case .volunteering: "Voluntariado"
        case .languages: "Idiomas"
        case .certifications: "Certificações"
        }
    }

    var firstDetail: ResumeField.Key? {
        switch self {
        case .experience: .title
        case .projects: .role
        case .education: .degree
        case .volunteering: .organization
        case .languages: .level
        case .personal, .summary, .skills, .awards, .certifications: nil
        }
    }

    var hasProperties: Bool {
        switch self {
        case .skills, .experience, .projects, .education, .volunteering, .languages: true
        case .personal, .summary, .awards, .certifications: false
        }
    }
}

public struct ResumeField: Hashable, Sendable {
    public enum Key: Sendable {
        case firstName
        case lastName
        case fullName
        case headline
        case email
        case phone
        case location
        case city
        case region
        case country
        case github
        case linkedin
        case portfolio
        case website
        case years
        case currentCompany
        case currentTitle
        case summary
        case text
        case title
        case degree
        case organization
        case level
        case role
        case url
        case start
        case end
        case aliases
        case platforms
        case skills
    }

    public enum Place: Sendable {
        case document
        case properties
    }

    public let key: Key
    public let item: ItemID?
    public let place: Place

    public init(_ key: Key, of item: ItemID? = nil, in place: Place = .document) {
        self.key = key
        self.item = item
        self.place = place
    }
}

public enum ResumeTarget: Hashable, Sendable {
    case section(ResumeSection)
    case item(ItemID)
    case field(ResumeField)
}

public struct ResumeSpot: Equatable, Sendable {
    public let section: ResumeSection
    public var entry: ItemID?
    public var field: ResumeField?
}
