import Foundation

public enum JobGroup: String, CaseIterable, Decodable, Sendable {
    case needsYou = "needs_you"
    case queue
    case failed
    case unfit
    case out
}

public enum JobStatus: String, CaseIterable, Decodable, Sendable {
    case new = "NEW"
    case queued = "QUEUED"
    case reviewGeo = "REVIEW_GEO"
    case gapPartial = "GAP_PARTIAL"
    case skippedTextareas = "SKIPPED_TEXTAREAS"
    case skippedLowConfidence = "SKIPPED_LOW_CONFIDENCE"
    case skippedDomain = "SKIPPED_DOMAIN"
    case skippedCaptcha = "SKIPPED_CAPTCHA"
    case skippedLogin = "SKIPPED_LOGIN"
    case skippedMedia = "SKIPPED_MEDIA"
    case skippedFormat = "SKIPPED_FORMAT"
    case failed = "FAILED"
    case rejected = "REJECTED"
    case skippedRules = "SKIPPED_RULES"
    case skippedCooldown = "SKIPPED_COOLDOWN"
    case skippedClosed = "SKIPPED_CLOSED"
}

public enum JobSection: CaseIterable, Sendable {
    case needsDecision
    case needsYourHands
    case willBeSent
    case willBeCompared
    case didNotArrive
    case mayHaveArrived
    case unfit
    case outsideRules
    case hasYourResume
    case closed

    public var mainStep: JobStep? {
        switch self {
        case .needsDecision, .didNotArrive, .mayHaveArrived, .unfit: .act(.requeue)
        case .needsYourHands: .open
        case .willBeSent, .willBeCompared, .outsideRules, .hasYourResume, .closed: nil
        }
    }
}

public enum JobStep: Hashable, Sendable {
    case act(JobAction)
    case open
}

extension [FoundJob] {
    public static let mostOpened = 10

    public var links: [URL] {
        count > Self.mostOpened ? [] : compactMap { EngineLinks.web($0.link) }
    }

    public var mainStep: JobStep? {
        let steps = Set(map(\.section)).map(\.mainStep)
        return steps.allSatisfy { $0 == steps.first } ? steps.first ?? nil : nil
    }

    public var steps: [JobStep] {
        let main = mainStep
        let canRequeue = contains { $0.actions.contains(.requeue) }
        let all: [JobStep] = (canRequeue ? [.act(.requeue)] : []) + [.act(.markApplied), .open]
        return (main.map { [$0] } ?? []) + all.filter { $0 != main }
    }
}

public enum JobAction: String, Decodable, Sendable {
    case requeue
    case markApplied = "mark_applied"
}

public struct FoundJob: Decodable, Equatable, Identifiable, Sendable {
    public let id: Int64
    public internal(set) var status: JobStatus
    public let group: JobGroup
    public let company: String
    public let title: String
    public let workplace: Workplace
    public let locations: [String]
    public let source: String
    public let link: String
    public let postedAt: Date
    public internal(set) var reason: String
    public let afterSubmit: Bool
    public let actions: [JobAction]

    public var section: JobSection {
        switch status {
        case .reviewGeo, .gapPartial: .needsDecision
        case .skippedTextareas, .skippedLowConfidence, .skippedDomain, .skippedCaptcha, .skippedLogin, .skippedMedia,
             .skippedFormat:
            .needsYourHands
        case .queued: .willBeSent
        case .new: .willBeCompared
        case .failed: afterSubmit ? .mayHaveArrived : .didNotArrive
        case .rejected: .unfit
        case .skippedRules: .outsideRules
        case .skippedCooldown: .hasYourResume
        case .skippedClosed: .closed
        }
    }
}

public struct JobsReport: Decodable, Equatable, Sendable {
    public struct Section: Equatable, Identifiable, Sendable {
        public let id: JobSection
        public let jobs: [FoundJob]
    }

    private enum CodingKeys: CodingKey {
        case cooldownDays
        case jobs
    }

    static let days = 30

    public let cooldownDays: Int
    public let jobs: [FoundJob]
    private let sections: [JobGroup: [Section]]
    private let rows: [JobGroup: [FoundJob]]
    private let searchTexts: [SearchText]

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        cooldownDays = try values.decode(Int.self, forKey: .cooldownDays)
        jobs = try values.decode([FoundJob].self, forKey: .jobs)
        sections = Dictionary(grouping: jobs, by: \.group).mapValues(Self.inSections)
        rows = sections.mapValues { $0.flatMap(\.jobs) }
        searchTexts = jobs.map(SearchText.init)
    }

    private static func inSections(_ jobs: [FoundJob]) -> [Section] {
        let sections = Dictionary(grouping: jobs, by: \.section)
        return JobSection.allCases.compactMap { id in sections[id].map { Section(id: id, jobs: $0) } }
    }

    public func sections(of group: JobGroup) -> [Section] {
        sections[group] ?? []
    }

    public subscript(group: JobGroup) -> [FoundJob] {
        rows[group] ?? []
    }

    func results(of search: String) -> [Section]? {
        let words = search.folded.split { $0.isWhitespace || $0 == "," }
        guard !words.isEmpty else { return nil }
        let found = zip(jobs, searchTexts).filter { _, text in words.allSatisfy(text.has) }
        return Self.inSections(found.map(\.0))
    }

    public static func decode(_ data: Data) throws(EngineError) -> JobsReport {
        try EngineJSON.decode(JobsReport.self, from: data)
    }
}

private struct SearchText: Equatable {
    let name: String
    let place: String

    init(_ job: FoundJob) {
        name = "\(job.company) \(job.title)".folded
        let text = job.placeText.folded
        place = ([text] + PlaceNames.synonyms(in: text)).joined(separator: " ")
    }

    func has(_ word: Substring) -> Bool {
        name.contains(word) || place.ranges(of: word).contains { range in
            range.lowerBound == place.startIndex || !place[place.index(before: range.lowerBound)].isLetter
        }
    }
}

extension String {
    var folded: String {
        applyingTransform(StringTransform("Latin-ASCII; Lower"), reverse: false) ?? lowercased()
    }
}

public struct JobResult: Decodable, Equatable, Sendable {
    public let id: Int64
    public let status: String
    public let detail: String
    public let error: String

    public static func decode(_ data: Data) throws(EngineError) -> [JobResult] {
        struct Report: Decodable {
            let results: [JobResult]
        }
        return try EngineJSON.decode(Report.self, from: data).results
    }
}
