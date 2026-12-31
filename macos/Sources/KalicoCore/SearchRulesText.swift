import Foundation

private let brazil = Locale(identifier: "pt_BR")

extension SearchRules.Place {
    private static let regions = [
        "Americas": "nas Américas",
        "Brazil": "no Brasil",
        "EMEA": "na EMEA",
        "Europe": "na Europa",
        "LATAM": "na América Latina",
        "North America": "na América do Norte",
        "United States": "nos EUA",
        "Worldwide": "no mundo",
    ]

    public var title: String {
        let place = Self.regions[name] ?? "em \(name)"
        return switch kind {
        case .remote: "Remoto \(place)"
        case .onsite: "Presencial \(place)"
        }
    }
}

extension SearchRules.Salary {
    private static let names = ["BRL": "reais", "EUR": "euros", "GBP": "libras", "USD": "dólares"]

    public var name: String {
        Self.names[currency] ?? currency
    }

    public var symbol: String {
        Locale(identifier: "\(brazil.identifier)@currency=\(currency)").currencySymbol ?? currency
    }
}

extension SearchRules.Gap {
    public var advice: String {
        switch self {
        case .terms: "Escreva pelo menos uma palavra."
        case .places: "Escolha pelo menos um lugar."
        }
    }
}

public struct MoneyText {
    public let amount: Int

    public init?(_ typed: String) {
        guard typed.wholeMatch(of: /[\d.]{0,11}/) != nil else { return nil }
        amount = Int(typed.replacing(".", with: "")) ?? 0
    }

    public static func text(_ amount: Int) -> String {
        amount > 0 ? amount.formatted(.number.locale(brazil)) : ""
    }
}
