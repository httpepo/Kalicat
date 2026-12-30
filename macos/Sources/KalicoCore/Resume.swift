import Foundation

public struct Resume: Codable, Equatable, Sendable {
    public var personal = Personal()
    public var summary: String?
    public var titles: [Item<Line>] = []
    public var skills: [Item<Skill>] = []
    public var experience: [Item<Experience>] = []
    public var education: [Item<Education>] = []
    public var awards: [Item<Line>] = []
    public var volunteering: [Item<Volunteer>] = []
    public var languages: [Item<Language>] = []
    public var certifications: [Item<Line>] = []
    public var projects: [Item<Project>] = []

    public init() {}
}

extension Resume {
    public struct Personal: Codable, Equatable, Sendable {
        public var firstName: String?
        public var lastName: String?
        public var name: String?
        public var headline: String?
        public var email: String?
        public var phone: String?
        public var location: String?
        public var city: String?
        public var region: String?
        public var country: String?
        public var links = Links()
        public var yearsOfExperience: Int?
        public var currentCompany: String?
        public var currentTitle: String?
    }

    public struct Links: Codable, Equatable, Sendable {
        public var github: String?
        public var linkedin: String?
        public var portfolio: String?
        public var website: String?
    }

    public struct Line: ItemValue {
        public var text = ""

        public init() {}

        public init(from decoder: any Decoder) throws {
            text = try decoder.singleValueContainer().decode(String.self)
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(text)
        }

        public var isBlank: Bool {
            text.isBlank
        }
    }

    public struct Skill: ItemValue {
        public var name = ""
        public var aliases: [Item<Line>] = []
        public var years: Double?

        public init() {}

        public var text: String {
            get { name }
            set { name = newValue }
        }

        public var isBlank: Bool {
            name.isBlank && aliases.allSatisfy(\.isBlank) && years == nil
        }
    }

    public struct Experience: ItemValue {
        public var company = ""
        public var title = ""
        public var location: String?
        public var start: String?
        public var end: String?
        public var bullets: [Item<Bullet>] = []

        public init() {}

        public var text: String {
            get { company }
            set { company = newValue }
        }

        public var isBlank: Bool {
            company.isBlank && title.isBlank && location == nil && start == nil && end == nil
                && bullets.allSatisfy(\.isBlank)
        }
    }

    public struct Bullet: ItemValue {
        public var text = ""
        public var skills: [Item<Line>] = []

        public init() {}

        public var isBlank: Bool {
            text.isBlank && skills.allSatisfy(\.isBlank)
        }
    }

    public struct Education: ItemValue {
        public var institution = ""
        public var degree: String?
        public var start: String?
        public var end: String?

        public init() {}

        public var text: String {
            get { institution }
            set { institution = newValue }
        }

        public var isBlank: Bool {
            institution.isBlank && degree == nil && start == nil && end == nil
        }
    }

    public struct Volunteer: ItemValue {
        public var role = ""
        public var organization = ""
        public var start: String?
        public var end: String?

        public init() {}

        public var text: String {
            get { role }
            set { role = newValue }
        }

        public var isBlank: Bool {
            role.isBlank && organization.isBlank && start == nil && end == nil
        }
    }

    public struct Language: ItemValue {
        public var name = ""
        public var level: String?

        public init() {}

        public var text: String {
            get { name }
            set { name = newValue }
        }

        public var isBlank: Bool {
            name.isBlank && level == nil
        }
    }

    public struct Project: ItemValue {
        public var name = ""
        public var role: String?
        public var platforms: [Item<Line>] = []
        public var url: String?
        public var start: String?
        public var end: String?
        public var summary = ""
        public var skills: [Item<Line>] = []

        public init() {}

        public var text: String {
            get { name }
            set { name = newValue }
        }

        public var isBlank: Bool {
            name.isBlank && role == nil && platforms.allSatisfy(\.isBlank) && url == nil && start == nil && end == nil
                && summary.isBlank && skills.allSatisfy(\.isBlank)
        }
    }
}

extension String {
    var isBlank: Bool {
        allSatisfy(\.isWhitespace)
    }
}

extension String? {
    public var orEmpty: String {
        get { self ?? "" }
        set { self = newValue.isEmpty ? nil : newValue }
    }
}
