import Foundation

extension Board.Column {
    public var title: String {
        switch self {
        case .sent: "Enviado"
        case .confirmed: "Confirmado"
        case .interview: "Entrevista"
        case .offer: "Proposta"
        case .closed: "Encerrado"
        }
    }

    public func spokenTitle(_ count: Int) -> String {
        "\(title), \(Phrasing.count(count, "candidatura", "candidaturas"))"
    }
}

extension Board.Card {
    public var isByHand: Bool {
        channel == "manual"
    }

    public var channelName: String {
        switch channel {
        case "manual": "à mão"
        case "email": "E-mail"
        default: Phrasing.site(channel)
        }
    }

    public var tag: String? {
        expired ? "Expirou" : nil
    }

    public var place: String {
        location ?? "não informado"
    }

    public func confirmation(_ phrasing: Phrasing) -> String {
        confirmedAt.map(phrasing.ago) ?? "ainda não"
    }

    public var spokenState: String {
        [column.title, tag, reply?.kind.title, note].compactMap(\.self).joined(separator: ". ")
    }
}

extension BoardModel {
    public var summary: String {
        isLoaded ? Phrasing.count(cards.count, "enviada", "enviadas") : ""
    }

    public func cooldownWarning(
        from day: Date, now: Date = .now, calendar: Calendar = .current,
    ) -> String? {
        guard cooldownDays > 0 else { return nil }
        let wait = Phrasing.count(cooldownDays, "dia", "dias")
        let start = calendar.isDate(day, inSameDayAs: now) ? "" : ", contados da data do envio"
        return "O Kalicat não vai se candidatar a essa empresa por \(wait)\(start)."
    }
}

extension BoardModel.Failure {
    public var title: String {
        switch edit.change {
        case let .move(column): "Não foi possível mover \(edit.card.company) para \(column.title)"
        case .note: "Não foi possível salvar a anotação de \(edit.card.company)"
        case .remove: "Não foi possível remover \(edit.card.company)"
        }
    }
}

public enum BoardNote {
    static let limit = 4000

    static func isTooLong(_ text: String) -> Bool {
        length(text) > limit
    }

    public static func warning(_ text: String) -> String? {
        guard isTooLong(text) else { return nil }
        return "A anotação tem \(length(text)) caracteres. Para salvar, deixe no máximo \(limit)."
    }

    private static func length(_ text: String) -> Int {
        text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count
    }
}
