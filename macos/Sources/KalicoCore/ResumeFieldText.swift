import Foundation

extension Resume.Personal {
    public var fullName: String {
        get { name ?? [firstName, lastName].compactMap(\.self).joined(separator: " ") }
        set {
            guard name == nil else {
                name = newValue
                return
            }
            let parts = parts(of: newValue)
            firstName.orEmpty = parts.first
            lastName.orEmpty = parts.last
        }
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
    private static let hiddenStarts = ["https://www.", "https://"]

    public var linkText: String {
        get { String(orEmpty.dropFirst(hiddenStart.count)) }
        set {
            let isWhole = newValue.isEmpty || newValue.contains("://") || (self != nil && !orEmpty.contains("://"))
            let start = newValue.hasPrefix("www.") || hiddenStart.isEmpty ? "https://" : hiddenStart
            orEmpty = isWhole ? newValue : start + newValue
        }
    }

    private var hiddenStart: String {
        Self.hiddenStarts.first { orEmpty.hasPrefix($0) && orEmpty != $0 } ?? ""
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
