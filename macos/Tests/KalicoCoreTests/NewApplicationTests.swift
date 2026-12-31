import Foundation
@testable import KalicoCore
import Testing

struct NewApplicationTests {
    private let calendar: Calendar
    private let now: Date

    init() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Sao_Paulo"))
        self.calendar = calendar
        now = try date("2026-12-14T01:30:00Z")
    }

    private func application(_ change: (inout NewApplication) -> Void = { _ in }) -> NewApplication {
        var application = NewApplication()
        application.company = "Acme"
        application.title = "iOS Engineer"
        application.appliedOn = now
        change(&application)
        return application
    }

    @Test func theEngineGetsOnlyWhatTheUserChose() {
        #expect(application().flags(now: now, calendar: calendar) == ["--company", "Acme", "--title", "iOS Engineer"])
    }

    @Test func theEngineGetsEverythingTheUserChose() throws {
        let yesterday = try date("2026-12-13T02:00:00Z")
        let chosen = application {
            $0.link = "https://jobs.example.com/acme"
            $0.appliedOn = yesterday
            $0.column = .interview
        }

        #expect(chosen.flags(now: now, calendar: calendar) == [
            "--company", "Acme", "--title", "iOS Engineer", "--link", "https://jobs.example.com/acme",
            "--date", "2026-12-12", "--column", "interview",
        ])
    }

    @Test(arguments: [("", "iOS Engineer"), ("!?", "iOS Engineer"), ("Acme", ""), ("Acme", "\n")])
    func theCompanyAndTheTitleAreRequired(_ company: String, _ title: String) {
        #expect(application().isComplete)
        #expect(application { $0.company = "99" }.isComplete)
        #expect(!application {
            $0.company = company
            $0.title = title
        }.isComplete)
    }

    @Test(arguments: [
        ("", true), ("https://jobs.example.com/acme", true), ("http://jobs.example.com/acme", true),
        ("jobs.example.com/acme", false), ("jobs@acme.com", false), ("file:///etc/passwd", false),
    ])
    func theLinkIsOptionalButMustBeAWebAddress(_ link: String, _ isUsable: Bool) {
        let application = application { $0.link = link }

        #expect(application.hasUsableLink == isUsable)
        #expect(application.isComplete == isUsable)
    }

    @Test(arguments: [
        ("", false, false), ("https://jobs.example.com/acme", false, false),
        ("h", false, true), ("HTTPS:/", false, true), (" http://", false, true),
        ("jobs.example.com/acme", true, true), ("httpx", true, true),
    ])
    func aLinkIsNotAProblemWhileItsStartIsTyped(_ link: String, _ whileTyping: Bool, _ afterwards: Bool) {
        let application = application { $0.link = link }

        #expect((application.linkProblem(isTyping: true) != nil) == whileTyping)
        #expect((application.linkProblem(isTyping: false) != nil) == afterwards)
    }

    @Test func aNoteOverTheLimitCannotBeSent() {
        #expect(application { $0.note = String(repeating: "a", count: 4000) }.isComplete)
        #expect(!application { $0.note = String(repeating: "a", count: 4001) }.isComplete)
    }
}
