import Foundation

public struct Phrasing: Equatable, Sendable {
    private static let listLimit = 4
    private static let siteNames = [
        "hackernews": "Hacker News",
        "remoteok": "RemoteOK",
        "smartrecruiters": "SmartRecruiters",
        "weworkremotely": "We Work Remotely",
        "workingnomads": "Working Nomads",
    ]

    let now: Date
    private let locale: Locale
    private let calendar: Calendar

    public init(
        now: Date = .now, locale: Locale = Locale(identifier: "pt_BR"), calendar: Calendar = .current,
    ) {
        self.now = now
        self.locale = locale
        self.calendar = calendar
    }

    private var style: Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
    }

    public func ago(_ date: Date) -> String {
        guard now.timeIntervalSince(date) >= 60 else { return "agora" }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.unitsStyle = .short
        let age = calendar.dateComponents([.month, .day], from: date, to: now)
        let text = if age.month == 0, let days = age.day, days >= 7 {
            formatter.localizedString(from: DateComponents(day: -days))
        } else {
            formatter.localizedString(for: date, relativeTo: now)
        }
        return text.hasSuffix(".") ? String(text.dropLast()) : text
    }

    func isToday(_ date: Date) -> Bool {
        calendar.isDate(date, inSameDayAs: now)
    }

    func dayFraction(_ date: Date) -> Double {
        Double(calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)) / (24 * 60)
    }

    func time(_ date: Date) -> String {
        date.formatted(style.hour().minute())
    }

    func around(_ date: Date) -> String {
        let hour = "por volta de \(time(date))"
        if isToday(date) {
            return hour
        }
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        if calendar.isDate(date, inSameDayAs: tomorrow) {
            return "amanhã, \(hour)"
        }
        return "em \(date.formatted(style.day().month(.wide))), \(hour)"
    }

    func list(_ names: [String]) -> String {
        var seen = Set<String>()
        let unique = names.filter { seen.insert($0).inserted }
        guard unique.count > Self.listLimit else { return unique.formatted(.list(type: .and).locale(locale)) }
        return "\(unique.prefix(Self.listLimit).joined(separator: ", ")) e mais \(unique.count - Self.listLimit)"
    }

    func sites(_ names: [String]) -> String {
        list(names.map(Self.site))
    }

    static func site(_ name: String) -> String {
        siteNames[name] ?? name.capitalized
    }

    static func count(_ number: Int, _ one: String, _ many: String) -> String {
        "\(number) \(number == 1 ? one : many)"
    }
}
