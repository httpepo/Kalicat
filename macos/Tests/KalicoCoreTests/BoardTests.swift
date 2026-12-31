import Foundation
@testable import KalicoCore
import Testing

struct BoardTests {
    private func board(_ changes: [String: Any]) throws -> Board {
        let card: [String: Any] = [
            "id": 1, "job_id": 1, "company": "Acme", "title": "iOS Engineer", "channel": "lever", "column": "sent",
            "expired": false, "applied_at": "2026-12-13T11:00:00-03:00", "added_by_hand": false,
        ]
        let cards = [card.merging(changes) { _, new in new }]
        return try .decode(JSONSerialization.data(withJSONObject: [
            "schema": 1, "cooldown_days": 120, "applications": cards,
        ]))
    }

    @Test func decodesTheBoardOfTheEngine() throws {
        let board = try Board.decode(Golden.data("applications"))
        let cards = board.applications

        #expect(board.cooldownDays == 120)
        #expect(cards.map(\.company) == [
            "Vela Robotics", "Quill & Co", "Tidewater Maps", "Orchard Labs", "Fable Audio", "Brisa Energia",
            "Cobalt Notes",
        ])
        #expect(cards.map(\.column) == [.sent, .interview, .confirmed, .interview, .offer, .closed, .closed])
        #expect(cards.map(\.expired) == [false, false, false, false, false, false, true])
        #expect(cards.map(\.addedByHand) == [false, false, false, false, false, true, false])
        #expect(try cards[2] == .init(
            id: 4, company: "Tidewater Maps", title: "iOS Engineer, Offline", location: "Remote - Europe",
            link: "https://jobs.example.com/tidewater", channel: "ashby", column: .confirmed, expired: false, note: nil,
            appliedAt: date("2026-12-12T16:00:00Z"), confirmedAt: date("2026-12-12T16:42:00Z"),
            resumePath: "data/resumes/Tidewater_Maps_iOS_Engineer_Offline.pdf", addedByHand: false, reply: nil,
        ))
        #expect(cards.map(\.reply?.kind) == [nil, .interview, nil, nil, .offer, .rejection, nil])
        #expect(try cards[1].reply == .init(
            kind: .interview, subject: "Can we talk on Thursday?", sender: "Marta Reis <marta@quill.example.com>",
            receivedAt: date("2026-12-13T17:20:00Z"),
        ))
        #expect(cards[3].note == "Conversa com a Marta na quinta, 14h\nLevar o portfólio")
        #expect(cards[5].location == nil && cards[5].link == nil && cards[5].resumePath == nil)
    }

    @Test func aColumnTheAppDoesNotKnowIsReported() {
        #expect {
            try board(["column": "archived"])
        } throws: { error in
            if case .badJSON = error as? EngineError { true } else { false }
        }
    }

    @Test(arguments: [("lever", "Lever", false), ("email", "E-mail", false), ("manual", "à mão", true)])
    func aCardNamesItsChannel(_ channel: String, _ name: String, _ isByHand: Bool) throws {
        let card = try #require(board(["channel": channel]).applications.first)

        #expect(card.channelName == name)
        #expect(card.isByHand == isByHand)
    }

    @Test func aCardIsReadWithItsColumnAndItsNote() throws {
        #expect(try board(["column": "offer"]).applications.first?.spokenState == "Proposta")
        #expect(try board(["column": "interview", "note": "Quinta, 14h"]).applications.first?.spokenState
            == "Entrevista. Quinta, 14h")
        let reply = [
            "kind": "interview", "subject": "Hello", "sender": "Marta <marta@acme.test>",
            "received_at": "2026-12-13T14:20:00-03:00",
        ]
        #expect(try board(["column": "sent", "note": "Quinta, 14h", "reply": reply]).applications.first?.spokenState
            == "Enviado. Quer conversar. Quinta, 14h")
    }

    @Test func aCardThatExpiredSaysSo() throws {
        let card = try #require(board(["column": "closed", "expired": true, "note": "Quinta, 14h"]).applications.first)

        #expect(card.tag == "Expirou")
        #expect(card.spokenState == "Encerrado. Expirou. Quinta, 14h")
        #expect(try board(["column": "closed"]).applications.first?.tag == nil)
    }

    @Test func aCardSaysWhatTheEngineDoesNotKnowYet() throws {
        let known = ["location": "Remote", "confirmed_at": "2026-12-13T14:00:00-03:00"]
        let card = try #require(board([:]).applications.first)
        let confirmed = try #require(board(known).applications.first)

        #expect(try card.confirmation(phrasing()) == "ainda não")
        #expect(card.place == "não informado")
        #expect(try confirmed.confirmation(phrasing()) == "há 1 h")
        #expect(confirmed.place == "Remote")
    }

    @Test func theCardThatChangedColumnIsFound() throws {
        let sent = try board(["id": 1]).applications
        let interview = try board(["id": 2, "column": "interview"]).applications
        let offer = try board(["id": 2, "column": "offer"]).applications
        let noted = try board(["id": 1, "note": "Quinta, 14h"]).applications

        #expect((sent + offer).firstMoved(since: sent + interview)?.id == 2)
        #expect((noted + interview).firstMoved(since: sent + interview) == nil)
        #expect((sent + interview).firstMoved(since: sent) == nil)
        #expect(sent.firstMoved(since: sent + interview) == nil)
    }

    @Test func aColumnIsReadWithItsCount() {
        #expect(Board.Column.sent.spokenTitle(0) == "Enviado, 0 candidaturas")
        #expect(Board.Column.offer.spokenTitle(1) == "Proposta, 1 candidatura")
    }

    @Test func aNoteOverTheLimitSaysHowLongItIs() {
        #expect(BoardNote.warning(String(repeating: "é", count: 4000) + " \n") == nil)
        #expect(BoardNote.warning(String(repeating: "é", count: 4001))
            == "A anotação tem 4001 caracteres. Para salvar, deixe no máximo 4000.")
        #expect(BoardNote.warning(String(repeating: "👩‍💻", count: 1334))
            == "A anotação tem 4002 caracteres. Para salvar, deixe no máximo 4000.")
    }
}

@MainActor
struct BoardSummaryTests {
    private let fake: FakeBoard
    private let model: BoardModel

    init() throws {
        fake = try FakeBoard()
        model = BoardModel(engine: fake.engine, home: fake.home)
    }

    @Test func theSummaryAgreesInNumber() async throws {
        #expect(model.summary.isEmpty)

        try fake.put(1, "Acme")
        await model.refresh()
        #expect(model.summary == "1 enviada")

        try fake.put(2, "Beta", in: .closed)
        await model.refresh()
        #expect(model.summary == "2 enviadas")
    }

    @Test func theCooldownIsExplainedOnlyWhenThereIsOne() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Sao_Paulo"))
        let now = try date("2026-12-13T18:00:00Z")
        let warning = { (day: Date) in model.cooldownWarning(from: day, now: now, calendar: calendar) }
        #expect(warning(now) == nil)
        await model.refresh()

        #expect(try warning(date("2026-12-13T03:30:00Z"))
            == "O Kalicat não vai se candidatar a essa empresa por 120 dias.")
        #expect(try warning(date("2026-12-13T02:30:00Z"))
            == "O Kalicat não vai se candidatar a essa empresa por 120 dias, contados da data do envio.")
    }
}
