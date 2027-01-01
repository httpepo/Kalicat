import Foundation

extension FoundJob {
    public func posted(_ phrasing: Phrasing) -> String {
        "Publicada \(phrasing.ago(postedAt)) no \(Phrasing.site(source))"
    }

    public func place(_ details: JobDetails?, _ phrasing: Phrasing) -> String {
        place(details, in: phrasing.list(PlaceNames.inPortuguese(places(details))))
    }

    var placeText: String {
        let place = place(nil, in: PlaceNames.inPortuguese(locations).joined(separator: ", "))
        return ([place, workplace(nil).otherNames] + locations).joined(separator: " ")
    }

    private func place(_ details: JobDetails?, in names: String) -> String {
        switch workplace(details) {
        case .remote: names.isEmpty ? "Remoto" : "Remoto (\(names))"
        case .hybrid: names.isEmpty ? "Híbrido" : "Híbrido em \(names)"
        case .onsite: names.isEmpty ? "Presencial" : "Presencial em \(names)"
        case .unknown: names
        }
    }

    func workplace(_ details: JobDetails?) -> Workplace {
        if let workplace = details?.workplace, workplace != .unknown {
            return workplace
        }
        guard workplace == .unknown else { return workplace }
        return places(details).contains { $0.contains(/(?i)\bremot[eoa]\b/) } ? .remote : .unknown
    }

    private func places(_ details: JobDetails?) -> [String] {
        details.flatMap { $0.locations.isEmpty ? nil : $0.locations } ?? locations
    }
}

extension Workplace {
    fileprivate var otherNames: String {
        switch self {
        case .unknown: ""
        case .remote: "remota remote"
        case .hybrid: "híbrida hybrid"
        case .onsite: "onsite on-site"
        }
    }
}

enum PlaceNames {
    private static let names: [String: String] = {
        let (english, portuguese) = (Locale(identifier: "en_US"), Locale(identifier: "pt_BR"))
        let regions = Locale.Region.isoRegions.map(\.identifier).compactMap { code in
            english.localizedString(forRegionCode: code).map { name in
                (name.lowercased(), portuguese.localizedString(forRegionCode: code) ?? name)
            }
        }
        let short = [
            "united states": "EUA", "united states of america": "EUA", "usa": "EUA", "us": "EUA", "u.s.": "EUA",
            "estados unidos": "EUA", "uk": "Reino Unido", "england": "Reino Unido", "inglaterra": "Reino Unido",
            "holanda": "Países Baixos", "czech republic": "Tchéquia", "república tcheca": "Tchéquia",
            "turkey": "Turquia", "korea": "Coreia do Sul", "uae": "Emirados Árabes Unidos", "eu": "União Europeia",
            "latam": "América Latina", "worldwide": "mundo todo", "anywhere": "mundo todo", "global": "mundo todo",
        ]
        return Dictionary(regions) { first, _ in first }.merging(short) { _, short in short }
    }()

    private static let synonyms: [[Substring]: String] = {
        let countries = Dictionary(grouping: names, by: \.value).map { shown, names in
            ([shown] + names.map(\.key)).map(\.folded)
        }
        return Dictionary(countries.flatMap { names in
            names.map { (words($0), names.joined(separator: " ")) }
        }) { first, _ in first }
    }()

    private static let longestName = synonyms.keys.map(\.count).max() ?? 0

    static func synonyms(in text: String) -> [String] {
        let words = words(text)
        return words.indices.flatMap { start in
            words[start...].prefix(longestName).indices.compactMap { synonyms[Array(words[start ... $0])] }
        }
    }

    private static func words(_ text: String) -> [Substring] {
        text.filter { $0 != "." }.split { !$0.isLetter && !$0.isNumber }.filter { $0 != "and" }
    }

    static func inPortuguese(_ locations: [String]) -> [String] {
        var seen = Set<String>()
        return locations.map(inPortuguese).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    private static func inPortuguese(_ location: String) -> String {
        let place = location.lowercased().contains("remot")
            ? location.replacing(/(?i)\b(?:fully |100% )?remot[eoa]\b/, with: "") : location
        return place
            .split { ",;()[]|".contains($0) }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " -–—/:·•")) }
            .filter { !$0.isEmpty }
            .map { names[$0.lowercased()] ?? $0 }
            .joined(separator: ", ")
    }
}

extension Phrasing {
    public func salary(_ salary: JobDetails.Salary) -> String {
        let (least, most) = (salary.min, salary.max)
        guard !salary.currency.isEmpty, least > 0 || most > 0 else { return salary.text }
        let range = if least == 0 {
            "Até \(money(most, salary.currency))"
        } else if most == 0 {
            "A partir de \(money(least, salary.currency))"
        } else if least < most {
            "\(money(least, salary.currency)) a \(short(most))"
        } else {
            money(most, salary.currency)
        }
        return switch salary.period {
        case .hour: "\(range) por hora"
        case .month: "\(range) por mês"
        case .year: "\(range) por ano"
        case .unknown: range
        }
    }

    func money(_ amount: Double, _ currency: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.locale = locale
        formatter.currencyCode = currency
        return "\(formatter.currencySymbol ?? currency)\u{A0}\(short(amount))"
    }

    private func short(_ amount: Double) -> String {
        amount.formatted(
            .number.notation(.compactName).precision(.fractionLength(0 ... 2)).locale(locale),
        )
    }
}
