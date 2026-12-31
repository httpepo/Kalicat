import Foundation

public struct DayLine: Equatable, Sendable {
    public struct Mark: Equatable, Identifiable, Sendable {
        public let id: Int
        public let fraction: Double
        public let isNext: Bool
        public let title: String
        public let detail: String
        public let spoken: String
    }

    public let now: Double
    public let nowText: String
    public let marks: [Mark]
    public let searches: [Double]
    public let spoken: String

    public init(_ status: EngineStatus?, _ health: Health?, _ phrasing: Phrasing) {
        let sent = status?.day.applications.filter { phrasing.isToday($0.at) } ?? []
        let searches = status?.day.searches.map(\.at).filter(phrasing.isToday) ?? []
        var marks = sent.enumerated().map { place, application in
            let hour = phrasing.time(application.at)
            return Mark(
                id: place, fraction: phrasing.dayFraction(application.at), isNext: false, title: application.company,
                detail: "Enviado às \(hour)", spoken: "\(application.company), às \(hour)",
            )
        }
        if health == .running, let next = status?.nextApplicationAt, next > phrasing.now, phrasing.isToday(next) {
            let hour = phrasing.time(next)
            marks.append(Mark(
                id: marks.count, fraction: phrasing.dayFraction(next), isNext: true, title: "Próximo envio",
                detail: "Por volta de \(hour)", spoken: "Próximo envio, por volta de \(hour)",
            ))
        }
        let hour = phrasing.time(phrasing.now)
        now = phrasing.dayFraction(phrasing.now)
        nowText = "agora, \(hour)"
        self.marks = marks
        self.searches = searches.map(phrasing.dayFraction)
        spoken = if status == nil {
            "Linha de hoje até \(hour)"
        } else {
            "Linha de hoje: \(Phrasing.count(sent.count, "envio", "envios")) e "
                + "\(Phrasing.count(searches.count, "busca", "buscas")) até \(hour)"
        }
    }

    public func mark(near fraction: Double, within reach: Double) -> Mark? {
        marks
            .filter { abs($0.fraction - fraction) <= reach }
            .min { abs($0.fraction - fraction) < abs($1.fraction - fraction) }
    }
}

extension EngineStatus {
    public var calendar: Calendar {
        var calendar = Calendar.current
        calendar.timeZone = TimeZone(identifier: timezone) ?? .current
        return calendar
    }
}
