import Foundation
@testable import KalicoCore
import Testing

struct AttentionTests {
    private func items(
        _ status: EngineStatus?,
        setup: Result<[SetupCheck], EngineError>? = .success([]),
    ) throws -> [Attention] {
        try Attention.items(setup: setup, status: status, update: nil, phrasing: phrasing())
    }

    private func only(_ changes: [String: Any]) throws -> Attention {
        let items = try items(quietStatus(changes))
        #expect(items.count == 1)
        return try #require(items.first)
    }

    @Test func theMostSeriousComesFirst() throws {
        let status = try quietStatus([
            "missing_skills": [["name": "GraphQL", "jobs": 3]],
            "replies": [reply("Orchard Labs", "offer", card: 7), reply("Acme", "interview", card: 3)],
            "sources": [
                source("himalayas", fetched: 0, error: "no route to host"),
                source("workable", fetched: 0, error: "HTTP 429 Too Many Requests"),
            ],
            "review": [job("Vela Robotics")],
            "breakers": [breaker("lever", retryAt: "2026-12-14T12:00:00-03:00")],
            "failed": [failedJob("Kite Freight", afterSubmit: false)],
            "cycle": [
                "started_at": "2026-12-13T14:40:00-03:00", "finished_at": "2026-12-13T14:46:00-03:00",
                "error": "collect: profile_rules.yaml: no rules",
            ],
        ])
        let checks = try SetupCheck.decode(Golden.data("onboard"))
        let problems = checks.filter { $0.state == .problem }.map(\.subject)
        let items = try items(status, setup: .success(checks))

        #expect(items.map(\.id) == [.reply(7), .reply(3)] + problems.map(Attention.Subject.check) + [
            .lastSearch, .failedApplications, .review, .pausedSite("lever"), .refusedSources, .failedSources,
            .missingSkills,
        ])
        #expect(items.map(\.severity) == [.news, .news] + Array(repeating: .problem, count: problems.count + 2)
            + [.decision, .note, .note, .note, .note])
    }

    @Test func nothingWrongIsAnEmptyList() throws {
        let checks = [
            SetupCheck(subject: .masterCV, state: .ok, detail: "master_cv.yaml"),
            SetupCheck(subject: .pandoc, state: .info, detail: "pandoc not found: optional"),
        ]

        #expect(try items(quietStatus(), setup: .success(checks)).isEmpty)
        #expect(try items(nil, setup: nil).isEmpty)
    }

    @Test func aProblemInAFileCarriesTheFileAndTheWordsOfTheEngine() throws {
        let files: [(SetupCheck.Subject, ConfigFile)] = [
            (.engine, .engine), (.profileRules, .profileRules), (.qaMemory, .qaMemory),
        ]
        let checks = files.map { SetupCheck(subject: $0.0, state: .problem, detail: "\($0.1.rawValue): broken") }
        let items = try items(nil, setup: .success(checks))

        #expect(items.map(\.fix) == files.map { .edit($0.1) })
        #expect(items.map(\.engineMessage) == files.map { "\($0.1.rawValue): broken" })
    }

    @Test(arguments: [
        ("master_cv.yaml: personal.email must be a real address", ResumeSection.personal),
        ("master_cv.yaml: experience[0].bullets[2] is empty; awards[1] is empty", .experience),
        ("master_cv.yaml: yaml: unmarshal errors:\n  line 3: field fone not found; skills[2].name is empty", .skills),
        ("open config/master_cv.yaml: no such file or directory", .personal),
    ])
    func aProblemInTheResumeOpensItsSection(_ message: String, _ section: ResumeSection) throws {
        let checks = [SetupCheck(subject: .masterCV, state: .problem, detail: message)]
        let item = try #require(items(nil, setup: .success(checks)).first)

        #expect(item.fix == .openResume(section))
        #expect(item.engineMessage == message)
    }

    @Test func aMissingModelOpensTheModelApp() throws {
        let checks = [SetupCheck(subject: .model, state: .problem, detail: "oMLX: connection refused")]

        #expect(try items(nil, setup: .success(checks)).map(\.fix) == [.openModelApp])
    }

    @Test func aMailboxThatIsNotReadyOpensItsSettings() throws {
        let checks = [SetupCheck(subject: .mailbox, state: .problem, detail: "mail.address is not set")]

        #expect(try items(nil, setup: .success(checks)).map(\.fix) == [.openAccess])
    }

    @Test func twoProblemsInTheSameFileAreOneItem() throws {
        let checks = [
            SetupCheck(subject: .masterCV, state: .problem, detail: "master_cv.yaml is missing"),
            SetupCheck(subject: .engine, state: .problem, detail: "engine.yaml: bad port"),
            SetupCheck(subject: .masterCV, state: .problem, detail: "open config/master_cv.yaml: no such file"),
        ]
        let items = try items(nil, setup: .success(checks))

        #expect(items.map(\.id) == [.check(.masterCV), .check(.engine)])
        #expect(items.first?.engineMessage == "master_cv.yaml is missing\nopen config/master_cv.yaml: no such file")
    }

    @Test func checksThatCannotRunAreAProblem() throws {
        let items = try items(quietStatus(), setup: .failure(.failed(exitCode: 1, output: "Error: disk full")))

        #expect(items.map(\.title) == ["Não foi possível verificar a configuração"])
        #expect(items.first?.engineMessage == "Error: disk full")
    }

    @Test func failedApplicationsSayWhichMayHaveArrived() throws {
        let mixed = try only(["failed": [
            failedJob("Kite Freight", afterSubmit: false), failedJob("Marble Games", afterSubmit: true),
        ]])
        let sent = try only(["failed": [failedJob("Marble Games", afterSubmit: true)]])
        let unsent = try only(["failed": [failedJob("Kite Freight", afterSubmit: false)]])

        #expect(mixed.title == "2 candidaturas falharam")
        #expect(mixed.detail == "Não chegou: Kite Freight. Pode ter chegado: Marble Games.")
        #expect(sent.title == "1 candidatura falhou")
        #expect(sent.detail == "Pode ter chegado: Marble Games.")
        #expect(unsent.detail == "Não chegou: Kite Freight.")
    }

    private func breaker(_ site: String, retryAt: String) -> [String: Any] {
        ["adapter": site, "consecutive_failures": 3, "paused_at": "2026-12-13T12:00:00-03:00",
         "retry_at": retryAt, "last_error": "no application form found on the page"]
    }

    @Test func aPausedSiteSaysWhenItRetries() throws {
        let tomorrow = try only(["breakers": [breaker("ashby", retryAt: "2026-12-14T12:00:00-03:00")]])
        let late = try only(["breakers": [breaker("ashby", retryAt: "2026-12-13T14:00:00-03:00")]])

        #expect(tomorrow.title == "Envios pelo Ashby em pausa")
        #expect(tomorrow.detail
            == "3 tentativas seguidas falharam. O Kalicat tenta de novo amanhã, por volta de 12:00.")
        #expect(tomorrow.engineMessage == "no application form found on the page")
        #expect(late.detail == "3 tentativas seguidas falharam. O Kalicat tenta de novo no próximo envio.")
    }

    @Test func aSiteThatStillWorksIsNotReported() throws {
        let closed: [String: Any] = ["adapter": "ashby", "consecutive_failures": 2, "last_error": "timeout"]

        #expect(try items(quietStatus(["breakers": [closed]])).isEmpty)
    }

    @Test func jobsInReviewAgreeInNumber() throws {
        #expect(try only(["review": [job("Vela Robotics")]]).title == "1 vaga espera sua decisão")
        #expect(try only(["review": [job("Vela Robotics"), job("Cedar Bank")]]).title == "2 vagas esperam sua decisão")
    }

    @Test func aCompanyThatWantsToTalkOpensItsCard() throws {
        let invited = try only(["replies": [reply("Acme", "interview", card: 3)]])
        #expect(invited.title == "Acme quer conversar com você")
        #expect(invited.detail == "iOS Engineer. O e-mail chegou há 2 h.")
        #expect(invited.fix == .openBoard(3))
        #expect(try only(["replies": [reply("Acme", "offer", card: 3)]]).title == "Acme fez uma proposta")
    }

    @Test func aMailboxThatFailsIsNotAFailedSearch() throws {
        func title(_ error: String) throws -> String {
            try only(["cycle": ["started_at": "2026-12-13T14:40:00-03:00", "error": error]]).title
        }
        #expect(try title("replies failed: imap: connection refused")
            == "Não foi possível ler as respostas das empresas")
        #expect(try title("match failed: oMLX is off\nreplies failed: imap: connection refused")
            == "A última busca teve um erro")
    }

    @Test func failedAndReviewedJobsOpenOnTheirGroup() throws {
        #expect(try only(["failed": [failedJob("Kite Freight", afterSubmit: false)]]).fix == .openJobs(.failed))
        #expect(try only(["review": [job("Vela Robotics")]]).fix == .openJobs(.needsYou))
    }

    private func reply(_ company: String, _ kind: String, card: Int) -> [String: Any] {
        ["application_id": card, "company": company, "title": "iOS Engineer", "kind": kind,
         "received_at": "2026-12-13T13:00:00-03:00"]
    }

    private func source(_ name: String, fetched: Int, error: String) -> [String: Any] {
        ["source": name, "started_at": "2026-12-13T14:40:00-03:00", "fetched": fetched, "inserted": 0, "error": error]
    }

    @Test func aSourceThatRefusedRequestsIsReportedEvenWithSomeResults() throws {
        let refused = try only(["sources": [
            source("workable", fetched: 12, error: "paused until the next run (429), 40 boards deferred"),
        ]])
        let two = try only(["sources": [
            source("workable", fetched: 0, error: "HTTP 429 Too Many Requests"),
            source("remoteok", fetched: 0, error: "HTTP 429 Too Many Requests"),
        ]])

        #expect(refused.title == "Workable recusou pedidos")
        #expect(two.title == "Workable e RemoteOK recusaram pedidos")
    }

    @Test func aSourceFailedOnlyWhenItFoundNothing() throws {
        let failed = try only(["sources": [
            source("hackernews", fetched: 0, error: "1 error(s), first: no route to host"),
            source("greenhouse", fetched: 412, error: "2 error(s), first: unexpected EOF"),
        ]])

        #expect(failed.title == "A busca falhou em Hacker News")
        #expect(failed.engineMessage == "1 error(s), first: no route to host")
    }

    @Test func missingSkillsPointToTheResume() throws {
        let one = try only(["missing_skills": [["name": "GraphQL", "jobs": 3]]])
        let two = try only(["missing_skills": [["name": "GraphQL", "jobs": 3], ["name": "Fastlane", "jobs": 2]]])

        #expect(one.title == "Currículo: 3 vagas pediram GraphQL")
        #expect(two.title == "Currículo: vagas pediram GraphQL e Fastlane")
        #expect(one.fix == .openResume(.skills))
    }
}

struct ActivityTextTests {
    private func entry(_ kind: String, _ values: [String: Any]) throws -> Activity {
        let entry = ["at": "2026-12-13T14:41:00-03:00", "kind": kind].merging(values) { _, new in new }
        return try #require(quietStatus(["activity": [entry]]).activity.first)
    }

    @Test func newJobsNameTheSitesAndAgreeInNumber() throws {
        let one = try entry("new_jobs", ["count": 1, "sources": ["weworkremotely"]])
        let nine = try entry("new_jobs", ["count": 9, "sources": ["ashby", "greenhouse"]])

        #expect(try one.text(phrasing()) == "1 vaga nova em We Work Remotely")
        #expect(try nine.text(phrasing()) == "9 vagas novas em Ashby e Greenhouse")
    }

    @Test(arguments: [
        ("submitted", "Currículo enviado para Eta, iOS Engineer"),
        ("confirmed", "Eta confirmou por e-mail que recebeu"),
        ("failed", "Falhou: Eta, iOS Engineer"),
        ("review", "Espera sua decisão: Eta, iOS Engineer"),
    ])
    func everyKindReadsAsASentence(_ kind: String, _ text: String) throws {
        let entry = try entry(kind, ["job_id": 8, "company": "Eta", "title": "iOS Engineer"])

        #expect(try entry.text(phrasing()) == text)
        #expect(entry.detail == nil)
    }

    @Test(arguments: [
        ("interview", "Eta quer conversar com você"),
        ("offer", "Eta fez uma proposta"),
        ("rejection", "Eta recusou a candidatura"),
    ])
    func aReplySaysWhatTheCompanyWants(_ kind: String, _ text: String) throws {
        let entry = try entry("reply", ["job_id": 8, "company": "Eta", "title": "iOS Engineer", "detail": kind])

        #expect(try entry.text(phrasing()) == text)
        #expect(entry.detail == nil)
    }

    @Test func aFailureKeepsTheWordsOfTheEngine() throws {
        let entry = try entry("failed", [
            "job_id": 7, "company": "Zeta", "title": "iOS Engineer", "detail": "fill \"School\": no option matches",
        ])

        #expect(entry.detail == "fill \"School\": no option matches")
    }
}

struct PhrasingTests {
    @Test(arguments: [
        ("2026-12-13T17:59:30Z", "agora"),
        ("2026-12-13T18:00:05Z", "agora"),
        ("2026-12-13T17:41:00Z", "há 19 min"),
        ("2026-12-13T15:00:00Z", "há 3 h"),
        ("2026-12-12T17:00:00Z", "há 1 dia"),
        ("2026-12-10T17:00:00Z", "há 3 dias"),
        ("2026-12-05T17:00:00Z", "há 8 dias"),
        ("2026-11-14T17:00:00Z", "há 29 dias"),
        ("2026-10-30T17:00:00Z", "há 1 mês"),
    ])
    func agoHasNoFullStop(_ moment: String, _ text: String) throws {
        #expect(try phrasing().ago(date(moment)) == text)
    }

    @Test func aroundNamesTheDayWhenItIsNotToday() throws {
        let phrasing = try phrasing()

        #expect(try phrasing.around(date("2026-12-14T01:31:00Z")) == "por volta de 22:31")
        #expect(try phrasing.around(date("2026-12-14T03:05:00Z")) == "amanhã, por volta de 00:05")
        #expect(try phrasing.around(date("2026-12-15T15:00:00Z")) == "em 15 de dezembro, por volta de 12:00")
    }

    @Test func hoursFollowTheRegionOfTheMac() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let phrasing = try Phrasing(
            now: date("2026-12-13T18:00:00Z"), locale: Locale(identifier: "pt_US"), calendar: calendar,
        )

        #expect(try phrasing.around(date("2026-12-13T22:31:00Z")).replacing("\u{202F}", with: " ")
            == "por volta de 10:31 PM")
    }

    @Test func longListsAreCutAndRepeatedNamesAreOne() throws {
        let phrasing = try phrasing()

        #expect(phrasing.list(["Acme"]) == "Acme")
        #expect(phrasing.list(["Acme", "Beta", "Acme"]) == "Acme e Beta")
        #expect(phrasing.list(["A", "B", "C", "D"]) == "A, B, C e D")
        #expect(phrasing.list(["A", "B", "C", "D", "E", "F"]) == "A, B, C, D e mais 2")
    }
}
