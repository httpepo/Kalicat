public struct Quantity: Equatable, Sendable {
    public let value: Int
    private let limits: ClosedRange<Int>
    private let step: Int

    init(_ value: Int, in limits: ClosedRange<Int>, by step: Int = 1) {
        self.value = value
        self.limits = limits
        self.step = step
    }

    public var lower: Int? {
        guard value > limits.lowerBound else { return nil }
        return max((value - 1) / step * step, limits.lowerBound)
    }

    public var higher: Int? {
        guard value < limits.upperBound else { return nil }
        return min((value / step + 1) * step, limits.upperBound)
    }
}

extension EngineSettings.Application {
    private static let shortestInterval = 5
    private static let longestInterval = 120

    public var perDay: Quantity {
        Quantity(maxPerDay, in: 1 ... 40)
    }

    public var minInterval: Quantity {
        Quantity(
            minIntervalMinutes, in: min(Self.shortestInterval, maxIntervalMinutes) ... maxIntervalMinutes, by: 5,
        )
    }

    public var maxInterval: Quantity {
        Quantity(maxIntervalMinutes, in: minIntervalMinutes ... max(Self.longestInterval, minIntervalMinutes), by: 5)
    }

    public var cooldown: Quantity {
        Quantity(companyCooldownDays, in: 90 ... 180, by: 10)
    }
}

extension EngineSettings.Model {
    public var answerTimeout: Quantity {
        Quantity(timeoutSeconds, in: 60 ... 900, by: 60)
    }
}
