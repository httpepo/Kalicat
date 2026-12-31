public struct OpeningClock: Equatable, Sendable {
    private static let arrival = 1.4
    private static let firstLook = 2.0
    private static let look = 1.7
    private static let lookStart = 1.7
    private static let lookEnd = 3.4
    static let goodbye = 3.6
    public static let end = 4.7

    private let readyAt: Double?

    public init(readyAt: Double?) {
        self.readyAt = readyAt
    }

    public func filmTime(at second: Double) -> Double {
        guard second >= Self.arrival else { return second }
        if let (start, film) = departure, second >= start {
            return film + second - start
        }
        let looking = second - Self.arrival
        guard looking >= Self.firstLook else { return second }
        return Self.lookStart + (looking - Self.firstLook).truncatingRemainder(dividingBy: Self.look)
    }

    public func isOver(at second: Double) -> Bool {
        filmTime(at: second) >= Self.end
    }

    private var departure: (start: Double, film: Double)? {
        guard let readyAt else { return nil }
        guard readyAt > Self.arrival else { return (Self.arrival, Self.goodbye) }
        let firstEnd = Self.arrival + Self.firstLook
        let looks = max(((readyAt - firstEnd) / Self.look).rounded(.up), 0)
        return (firstEnd + looks * Self.look, Self.lookEnd)
    }
}
