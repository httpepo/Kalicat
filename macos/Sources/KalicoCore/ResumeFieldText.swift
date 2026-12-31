import Foundation

extension Resume.Personal {
    public var fullName: String {
        get { name ?? bothNames }
        set {
            let former = name.map(Self.words)
            let isBothNames = former.map { $0.isEmpty || $0 == Self.words(bothNames) } ?? true
            if former != nil {
                name = newValue
            }
            guard isBothNames, former == nil || !Self.words(newValue).isEmpty else { return }
            let parts = parts(of: newValue)
            firstName.orEmpty = parts.first
            lastName.orEmpty = parts.last
        }
    }

    private var bothNames: String {
        [firstName, lastName].compactMap(\.self).joined(separator: " ")
    }

    private static func words(_ text: String) -> [Substring] {
        text.split(whereSeparator: \.isWhitespace)
    }

    private func parts(of text: String) -> (first: String, last: String) {
        if let firstName, text.hasPrefix("\(firstName) ") {
            return (firstName, String(text.dropFirst(firstName.count + 1)))
        }
        if let lastName, text.hasSuffix(" \(lastName)") {
            return (String(text.dropLast(lastName.count + 1)), lastName)
        }
        let words = text.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        return (words.first ?? "", words.dropFirst().first ?? "")
    }
}

extension String? {
    private static let hostsWithoutWWW = ["linkedin.com", "github.com"]

    public var linkText: String {
        get { String(orEmpty.dropFirst(hiddenStart.count)) }
        set {
            let isWhole = newValue.isEmpty || newValue.contains("://") || (self != nil && !orEmpty.contains("://"))
            let isSameHost = Self.hostsWithoutWWW.contains { newValue.hasPrefix($0) }
            orEmpty = isWhole ? newValue : (isSameHost && !hiddenStart.isEmpty ? hiddenStart : "https://") + newValue
        }
    }

    private var hiddenStart: String {
        if Self.hostsWithoutWWW.contains(where: { orEmpty.hasPrefix("https://www.\($0)") }) {
            "https://www."
        } else {
            orEmpty.hasPrefix("https://") && orEmpty != "https://" ? "https://" : ""
        }
    }
}

extension [Item<Resume.Line>] {
    public var namesText: String {
        get { filter { !$0.isBlank }.map(\.value.text).joined(separator: ", ") }
        set {
            var known = self
            self = newValue.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .map { name in
                    if let index = known.firstIndex(where: { $0.value.text == name }) {
                        return known.remove(at: index)
                    }
                    var line = Resume.Line()
                    line.text = name
                    return Item(line)
                }
        }
    }
}

extension Double? {
    public var yearsText: String {
        get { YearsText.text(self) }
        set {
            if let typed = YearsText(newValue) {
                self = typed.years
            }
        }
    }
}
