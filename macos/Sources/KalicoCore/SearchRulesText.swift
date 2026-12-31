import Foundation

private let brazil = Locale(identifier: "pt_BR")

extension SearchRules.Place {
    private static let regions = [
        "Americas": "nas Américas",
        "Brazil": "no Brasil",
        "EMEA": "na EMEA",
        "Europe": "na Europa",
        "Ireland": "na Irlanda",
        "LATAM": "na América Latina",
        "North America": "na América do Norte",
        "United Kingdom": "no Reino Unido",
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

    var limit: String? {
        if largeCompaniesOnly == true {
            "\(title) só vale para as empresas da sua lista."
        } else {
            needsVisa == true ? "\(title) só vale com patrocínio de visto." : nil
        }
    }
}

extension SearchRules {
    public static let payNote = "É também a pretensão que o Kalicat informa nos formulários."

    public var placesNote: String? {
        let limits = places.filter(\.isOn).compactMap(\.limit)
        return limits.isEmpty ? nil : limits.joined(separator: " ")
    }
}

extension SearchRules.Salary {
    private static let names = [
        "AUD": "dólares australianos",
        "BRL": "reais",
        "CAD": "dólares canadenses",
        "EUR": "euros",
        "GBP": "libras",
        "USD": "dólares",
    ]

    public var name: String {
        Self.names[currency] ?? currency
    }

    public var symbol: String {
        Locale(identifier: "\(brazil.identifier)@currency=\(currency)").currencySymbol ?? currency
    }

    public var note: String? {
        let onsiteText = onsite.map { "Presencial: \(symbol) \(MoneyText.text($0))." }
        let preference = amount > 0 && !isRequired ? "É só uma preferência: vaga que paga menos também entra." : nil
        let texts = [preference, onsiteText].compactMap(\.self)
        return texts.isEmpty ? nil : texts.joined(separator: " ")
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
