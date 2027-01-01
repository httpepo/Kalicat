import Foundation

extension FoundJob {
    public func posted(_ phrasing: Phrasing) -> String {
        "Publicada \(phrasing.ago(postedAt)) no \(Phrasing.site(source))"
    }

    public func place(_ details: JobDetails?, _ phrasing: Phrasing) -> String {
        place(details, joined: phrasing.list)
    }

    var searchText: String {
        let place = place(nil) { $0.joined(separator: ", ") }
        return ([company, title, place] + locations).joined(separator: " ")
    }

    private func place(_ details: JobDetails?, joined: ([String]) -> String) -> String {
        let names = PlaceNames.inPortuguese(places(details))
        let list = joined(names)
        return switch workplace(details) {
        case .remote: names.isEmpty ? "Remoto" : "Remoto (\(list))"
        case .hybrid: names.isEmpty ? "Híbrido" : "Híbrido em \(list)"
        case .onsite: names.isEmpty ? "Presencial" : "Presencial em \(list)"
        case .unknown: list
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
            "uk": "Reino Unido", "eu": "União Europeia", "latam": "América Latina", "worldwide": "mundo todo",
            "anywhere": "mundo todo", "global": "mundo todo",
        ]
        return Dictionary(regions) { first, _ in first }.merging(short) { _, short in short }
    }()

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
