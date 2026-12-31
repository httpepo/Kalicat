import Foundation

public struct YearsText {
    public let years: Double?

    public init?(_ typed: String, isWhole: Bool = false) {
        guard typed.wholeMatch(of: isWhole ? /\d{0,2}/ : /\d{0,2}(?:[.,]\d?)?/) != nil else { return nil }
        let number = Double(typed.replacing(",", with: ".")) ?? 0
        years = number > 0 ? number : nil
    }

    public static func text(_ years: Double?, locale: Locale = Locale(identifier: "pt_BR")) -> String {
        years?.formatted(.number.grouping(.never).precision(.fractionLength(0 ... 15)).locale(locale)) ?? ""
    }
}

extension Int? {
    public var years: Double? {
        get { map(Double.init) }
        set { self = newValue.map { Int($0) } }
    }
}
