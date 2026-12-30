import Foundation

public struct NewApplication: Equatable, Sendable {
    public var company = ""
    public var title = ""
    public var link = ""
    public var appliedOn = Date.now
    public var column = Board.Column.sent
    public var note = ""

    public init() {}

    public var isComplete: Bool {
        company.contains { $0.isLetter || $0.isNumber } && !title.isBlank && hasUsableLink
            && !BoardNote.isTooLong(note)
    }

    public var hasUsableLink: Bool {
        link.isBlank || EngineLinks.web(link).map { $0.scheme != "mailto" } ?? false
    }

    func flags(now: Date = .now, calendar: Calendar = .current) -> [String] {
        var flags = ["--company", company, "--title", title]
        if !link.isBlank {
            flags += ["--link", link]
        }
        if !calendar.isDate(appliedOn, inSameDayAs: now) {
            let day = Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day()
            flags += ["--date", appliedOn.formatted(day)]
        }
        if column != .sent {
            flags += ["--column", column.rawValue]
        }
        return flags
    }
}

extension String {
    fileprivate var isBlank: Bool {
        allSatisfy(\.isWhitespace)
    }
}
