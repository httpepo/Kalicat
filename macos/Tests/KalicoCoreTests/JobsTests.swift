import Foundation
@testable import KalicoCore
import Testing

func foundJob(_ id: Int64, _ company: String, _ changes: [String: Any] = [:]) -> [String: Any] {
    let job: [String: Any] = [
        "id": id, "status": "REVIEW_GEO", "group": "needs_you", "company": company, "title": "iOS Engineer",
        "workplace": "", "locations": ["Berlin"], "source": "lever", "link": "https://jobs.example.com/\(id)",
        "posted_at": "2026-12-13T09:00:00-03:00", "reason": "geographic concern", "after_submit": false,
        "actions": ["requeue", "mark_applied"],
    ]
    return job.merging(changes) { _, new in new }
}

func jobsData(_ jobs: [[String: Any]]) throws -> Data {
    try JSONSerialization.data(withJSONObject: ["schema": 1, "cooldown_days": 120, "jobs": jobs])
}

func resultsData(_ results: [[String: Any]]) throws -> Data {
    let done: [String: Any] = ["status": "QUEUED", "detail": "requeue 1", "error": ""]
    return try JSONSerialization.data(withJSONObject: [
        "schema": 1, "results": results.map { done.merging($0) { _, new in new } },
    ])
}

func applicationSettings(least: Int, most: Int) throws -> EngineSettings {
    try .decode(settingsData(least: least, most: most))
}

func settingsData(least: Int, most: Int) throws -> Data {
    try JSONSerialization.data(withJSONObject: [
        "schema": 1,
        "application": [
            "max_per_day": 20, "min_interval_minutes": least, "max_interval_minutes": most,
            "company_cooldown_days": 120, "keep_awake": true,
        ],
        "alerts": ["mac_notification": true, "email": true],
        "llm": ["base_url": "", "chat_model": "", "timeout_seconds": 300, "reranker_url": "", "has_key": true],
        "browser": ["chrome_path": "", "found": ""],
        "mail": ["address": "", "is_configured": true, "has_password": true],
    ])
}

struct FoundJobTests {
    @Test func decodesTheListOfTheEngine() throws {
        let report = try JobsReport.decode(Golden.data("jobs"))
        let vela = try #require(report.jobs.first { $0.company == "Vela Robotics" })
        let marble = try #require(report.jobs.first { $0.company == "Marble Games" })
        let juniper = try #require(report.jobs.first { $0.company == "Juniper Fit" })
        let pebble = try #require(report.jobs.first { $0.company == "Pebble Legal" })

        #expect(report.cooldownDays == 120)
        #expect(JobGroup.allCases.map { report[$0].count } == [10, 2, 2, 1, 3])
        #expect(JobGroup.allCases.flatMap { report[$0] }.count == report.jobs.count)
        #expect(vela.group == .needsYou)
        #expect(vela.status == .reviewGeo)
        #expect(vela.workplace == .remote && pebble.workplace == .onsite)
        #expect(juniper.locations == ["Zurich, Switzerland", "Lisbon"])
        #expect(vela.link == "https://jobs.example.com/velarobotics")
        #expect(try vela.postedAt == date("2026-12-13T11:00:00Z"))
        #expect(vela.reason == "the posting asks for work authorization in Germany")
        #expect(vela.actions == [.requeue, .markApplied])
        #expect(marble.afterSubmit && !vela.afterSubmit)
    }

    @Test func eachGroupListsItsSectionsInOrder() throws {
        let report = try JobsReport.decode(Golden.data("jobs"))
        let sections = JobGroup.allCases.map { report.sections(of: $0).map(\.id) }

        #expect(sections == [
            [.needsDecision, .needsYourHands], [.willBeSent, .willBeCompared], [.didNotArrive, .mayHaveArrived],
            [.unfit], [.outsideRules, .hasYourResume, .closed],
        ])
        #expect(report.sections(of: .needsYou).map { $0.jobs.map(\.company) } == [
            ["Vela Robotics", "Cedar Bank", "Tidewater Maps"],
            ["Tern Weather", "Harbor Lane", "Opal Dental", "Basil Kitchens", "Drift Cinema", "Paper Crane",
             "Juniper Fit"],
        ])
        #expect(report[.queue].map(\.company) == ["Papaya Travel", "Meridian Rail"])
    }

    @Test func theGoldenFileCoversEveryStatus() throws {
        let report = try JobsReport.decode(Golden.data("jobs"))

        #expect(Set(report.jobs.map(\.status)) == Set(JobStatus.allCases))
    }

    @Test func everyStatusHasItsOwnSentence() throws {
        let jobs = try JobsReport.decode(Golden.data("jobs")).jobs
        let sentences = Dictionary(grouping: jobs, by: \.why).mapValues { Set($0.map(\.status)) }

        #expect(sentences.values.allSatisfy { $0.count == 1 })
        #expect(sentences.count == JobStatus.allCases.count + 1)
        #expect(sentences.keys.allSatisfy { !$0.isEmpty && !$0.hasSuffix(".") })
    }

    @Test func aFailureThatMayHaveArrivedSaysSo() throws {
        let failed = try JobsReport.decode(Golden.data("jobs"))[.failed]

        #expect(failed.map(\.why) == ["O envio deu erro", "Pode ter chegado à empresa"])
    }

    @Test func everyGroupHasItsOwnNameAndEmptyMessage() {
        #expect(JobGroup.allCases.map(\.title) == [
            "Precisa de você", "Na fila", "Falharam", "Não combinaram", "Fora das regras",
        ])
        #expect(Set(JobGroup.allCases.map(\.emptyTitle)).count == JobGroup.allCases.count)
        #expect(Set(JobGroup.allCases.map(\.emptyText)).count == JobGroup.allCases.count)
    }

    @Test func everySectionHasItsOwnName() {
        #expect(JobSection.allCases.map(\.title) == [
            "Esperam sua decisão", "Só você consegue enviar", "Vão ser enviadas", "Esperam a avaliação",
            "Não chegaram", "Podem ter chegado", "Recusadas pelo currículo", "Fora das suas regras",
            "Já têm seu currículo", "Fechadas",
        ])
    }
}

struct JobSearchTests {
    private let farol = foundJob(1, "Estúdio Farol", [
        "title": "iOS Engineer, Pagamentos", "workplace": "hybrid", "locations": ["Zurich, Switzerland", "Wrocław"],
    ])
    private let vela = foundJob(2, "Vela Robotics", ["title": "Mobile Developer", "locations": ["Remote, US"]])
    private let cedar = foundJob(3, "Cedar Bank", ["title": "Mobile Developer", "workplace": "onsite"])

    private func found(_ search: String) throws -> [FoundJob.ID]? {
        try JobsReport.decode(jobsData([farol, vela, cedar])).results(of: search)?.flatMap(\.jobs).map(\.id)
    }

    @Test func aSearchLooksInEveryGroupAndKeepsTheOrderOfTheSections() throws {
        let results = try #require(JobsReport.decode(Golden.data("jobs")).results(of: "engineer"))

        #expect(results.map(\.id) == JobSection.allCases)
        #expect(results.first { $0.id == .needsYourHands }?.jobs.map(\.company) == [
            "Tern Weather", "Basil Kitchens", "Drift Cinema", "Paper Crane", "Juniper Fit",
        ])
    }

    @Test(arguments: [
        "farol", "FAROL", "Estúdio", "estudio", "ESTÚDIO", "gament", "pagamentos ios", "  zurich   engineer farol ",
        "switzerland", "suica", "Suíça", "wroclaw", "farol, ios", "Estúdio Farol, iOS Engineer",
    ])
    func everyWordIsInTheCompanyTheTitleOrThePlace(_ search: String) throws {
        #expect(try found(search) == [1])
    }

    @Test(arguments: [
        ("hibrido", 1), ("híbrida", 1), ("hybrid", 1), ("remoto", 2), ("remota", 2), ("remote", 2),
        ("Remoto (EUA)", 2), ("presencial", 3), ("onsite", 3), ("on-site", 3),
    ])
    func theWorkplaceIsSearchedInPortugueseAndInEnglish(_ search: String, _ job: FoundJob.ID) throws {
        #expect(try found(search) == [job])
    }

    @Test(arguments: ["EUA", "Estados Unidos", "United States", "USA", "us"])
    func aCountryIsFoundByEveryNameItHas(_ search: String) throws {
        #expect(try found(search) == [2])
    }

    @Test(arguments: [
        ("US only", "eua"), ("Remote within the U.S.", "estados unidos"), ("Anywhere in the World", "mundo todo"),
        ("Netherlands - HQ", "países baixos"), ("EU/LatAm/US", "américa latina"), ("Bosnia and Herzegovina", "bósnia"),
        ("Remoto, Brasil", "brazil"), ("São Paulo, Brazil", "brasil"), ("Amsterdam, Netherlands", "holanda"),
        ("London, England", "reino unido"), ("Manchester, UK", "inglaterra"), ("Istanbul, Turkey", "turquia"),
        ("Prague, Czech Republic", "república tcheca"), ("Dubai, UAE", "emirados"), ("Seoul, Korea", "coreia"),
    ])
    func aCountryIsFoundHoweverItIsWritten(_ place: String, _ search: String) throws {
        let report = try JobsReport.decode(jobsData([foundJob(1, "Vela Robotics", ["locations": [place]])]))

        #expect(report.results(of: search)?.flatMap(\.jobs).map(\.id) == [1])
    }

    @Test func thePlaceIsSearchedAsTheSiteWroteItToo() throws {
        let job = foundJob(1, "Vela Robotics", ["workplace": "hybrid", "locations": ["Remote, Berlin"]])

        #expect(try JobsReport.decode(jobsData([job])).results(of: "remote berlin")?.flatMap(\.jobs).map(\.id) == [1])
    }

    @Test func aPlaceIsFoundOnlyFromTheStartOfAWord() throws {
        let report = try JobsReport.decode(jobsData([
            foundJob(1, "Vela Robotics", ["title": "Designer", "locations": ["Palestinian Territories", "Romania"]]),
        ]))

        #expect(report.results(of: "ios") == [])
        #expect(report.results(of: "oman") == [])
        #expect(report.results(of: "territorios romenia")?.flatMap(\.jobs).map(\.id) == [1])
    }

    @Test func aJobWithoutOneOfTheWordsIsNotFound() throws {
        #expect(try found("mobile developer") == [2, 3])
        #expect(try found("mobile developer cedar") == [3])
        #expect(try found("mobile farol") == [])
        #expect(try found("lever") == [])
    }

    @Test(arguments: ["", "   ", "\t\n", " , "])
    func aSearchWithoutWordsIsNoSearch(_ search: String) throws {
        #expect(try found(search) == nil)
    }
}

struct JobStepTests {
    private func jobs() throws -> [JobStatus: FoundJob] {
        let jobs = try JobsReport.decode(Golden.data("jobs")).jobs.filter { !$0.afterSubmit }
        return Dictionary(jobs.map { ($0.status, $0) }) { first, _ in first }
    }

    @Test func theMainStepIsTheOneThatSolvesTheJob() throws {
        let steps = try jobs().mapValues(\.section.mainStep)

        #expect(steps.filter { $0.value == .act(.requeue) }.keys.sorted(by: { $0.rawValue < $1.rawValue })
            == [.failed, .gapPartial, .rejected, .reviewGeo])
        #expect(steps.filter { $0.value == .open }.count == 7)
        #expect(steps.filter { $0.value == nil }.count == 5)
    }

    @Test func theMainStepIsAlwaysSomethingTheEngineAccepts() throws {
        for job in try JobsReport.decode(Golden.data("jobs")).jobs {
            if case let .act(action) = job.section.mainStep {
                #expect(job.actions.contains(action), "\(job.status)")
            }
        }
    }

    @Test func severalJobsHaveAMainStepOnlyWhenTheyShareIt() throws {
        let jobs = try jobs()
        let several = { (statuses: JobStatus...) in statuses.compactMap { jobs[$0] } }

        #expect(several(.reviewGeo, .gapPartial).mainStep == .act(.requeue))
        #expect(several(.skippedCaptcha, .skippedLogin).mainStep == .open)
        #expect(several(.reviewGeo, .skippedLogin).mainStep == nil)
        #expect(several(.queued, .new).mainStep == nil)
        #expect(several().mainStep == nil)
    }

    @Test func theMainStepComesFirstAndNoneRepeats() throws {
        let jobs = try jobs()
        let steps = { (statuses: JobStatus...) in statuses.compactMap { jobs[$0] }.steps }

        #expect(steps(.gapPartial) == [.act(.requeue), .act(.markApplied), .open])
        #expect(steps(.rejected) == [.act(.requeue), .act(.markApplied), .open])
        #expect(steps(.skippedTextareas) == [.open, .act(.requeue), .act(.markApplied)])
        #expect(steps(.skippedCaptcha) == [.open, .act(.markApplied)])
        #expect(steps(.queued) == [.act(.markApplied), .open])
        #expect(steps(.skippedRules) == [.act(.requeue), .act(.markApplied), .open])
        #expect(steps(.gapPartial, .skippedCaptcha) == [.act(.requeue), .act(.markApplied), .open])
    }

    @Test func severalJobsSayWhatWillNotWorkForAllOfThem() throws {
        let jobs = try jobs()
        let several = { (statuses: JobStatus...) in statuses.compactMap { jobs[$0] } }

        #expect(several(.reviewGeo, .gapPartial).title == "2 vagas escolhidas")
        #expect(several(.reviewGeo, .gapPartial).hint == "O que você fizer vale para todas.")
        #expect(several(.reviewGeo, .skippedLogin).hint == "Só 1 dessas vagas pode ir para a fila.")
        #expect(several(.reviewGeo, .gapPartial, .skippedLogin).hint == "Só 2 dessas vagas podem ir para a fila.")
        #expect(several(.queued, .new).hint == "O que você fizer vale para todas.")
        let many = try JobsReport.decode(jobsData((1 ... 11).map { foundJob($0, "Empresa \($0)") })).jobs
        #expect(many.hint == "O que você fizer vale para todas. Para abrir, escolha até 10.")
    }

    @Test func onlyWhatHasANextStepHasAHint() throws {
        let hints = try jobs().mapValues { $0.hint(nil) }

        #expect(hints.filter { $0.value == nil }.keys.sorted(by: { $0.rawValue < $1.rawValue })
            == [.new, .skippedClosed, .skippedCooldown])
        #expect(hints.values.allSatisfy { $0?.hasSuffix(".") ?? true })
    }

    @Test(arguments: [
        (20, 40, "20 a 40 minutos"), (30, 30, "30 minutos"), (1, 1, "1 minuto"),
    ])
    func theQueueSaysHowLongItWaitsBetweenApplications(_ least: Int, _ most: Int, _ interval: String) throws {
        let pace = try applicationSettings(least: least, most: most).application

        #expect(try jobs()[.queued]?.hint(pace) == "O Kalicat envia uma por vez, com \(interval) entre elas.")
        #expect(try jobs()[.queued]?.hint(nil) == "O Kalicat envia uma por vez, com um intervalo entre elas.")
    }
}

struct JobCommandTextTests {
    private func command(_ action: JobAction, _ jobs: [[String: Any]]) throws -> JobCommand {
        try JobCommand(action: action, jobs: JobsReport.decode(jobsData(jobs)).jobs)
    }

    private let unfit: [String: Any] = ["group": "unfit", "status": "REJECTED"]
    private let mayHaveArrived: [String: Any] = ["group": "failed", "status": "FAILED", "after_submit": true]

    @Test func markingSaysHowLongTheCompanyIsLeftAlone() throws {
        let one = try command(.markApplied, [foundJob(1, "Vela Robotics")])
        let two = try command(.markApplied, [foundJob(1, "Vela Robotics"), foundJob(2, "Cedar Bank")])

        #expect(one.question == "Você já se candidatou a esta vaga?")
        #expect(try one.warning(cooldownDays: 90, phrasing())
            == "O Kalicat não vai enviar currículo para Vela Robotics nos próximos 90 dias. A vaga sai desta lista.")
        #expect(two.question == "Você já se candidatou a estas 2 vagas?")
        #expect(try two.warning(cooldownDays: 120, phrasing())
            == "O Kalicat não vai enviar currículo para Vela Robotics e Cedar Bank nos próximos 120 dias. "
            + "As vagas saem desta lista.")
    }

    @Test func sendingAgainNamesOnlyTheCompaniesThatMayHaveIt() throws {
        let one = try command(.requeue, [foundJob(1, "Marble Games", mayHaveArrived)])
        let mixed = try command(.requeue, [
            foundJob(1, "Marble Games", mayHaveArrived), foundJob(2, "Kite Freight"),
            foundJob(3, "Lumen Bikes", mayHaveArrived),
        ])

        #expect(one.question == "Enviar de novo para Marble Games?")
        #expect(try one.warning(cooldownDays: 120, phrasing()) == "A candidatura para Marble Games pode ter chegado. "
            + "Confira seu e-mail antes, para não enviar o currículo duas vezes.")
        #expect(mixed.question == "Mandar 3 vagas para a fila?")
        #expect(try mixed.warning(cooldownDays: 120, phrasing())
            == "As candidaturas para Marble Games e Lumen Bikes podem ter chegado. "
            + "Confira seu e-mail antes, para não enviar o currículo duas vezes.")
    }

    @Test func jobsThatDidNotFitAreEvaluatedAgain() throws {
        let queue = try command(.requeue, [foundJob(1, "Vela Robotics")])
        let evaluate = try command(.requeue, [foundJob(1, "Atlas Grocery", unfit), foundJob(2, "Hollow Tree", unfit)])

        #expect(queue.title == "Mandar para a fila")
        #expect(queue.progress == "Mandando Vela Robotics para a fila…")
        #expect(evaluate.title == "Avaliar de novo")
        #expect(evaluate.progress == "Mandando 2 vagas para avaliação…")
    }

    @Test func jobsOfSeveralGroupsGoToTheQueue() throws {
        let mixed = try command(.requeue, [foundJob(1, "Atlas Grocery", unfit), foundJob(2, "Vela Robotics")])

        #expect(mixed.title == "Mandar para a fila")
        #expect(mixed.progress == "Mandando 2 vagas para a fila…")
        #expect(mixed.done == "2 vagas foram para a fila.")
    }

    @Test func whatWasDoneAgreesInNumber() throws {
        let (vela, cedar) = (foundJob(1, "Vela Robotics"), foundJob(2, "Cedar Bank"))
        let (atlas, hollow) = (foundJob(3, "Atlas Grocery", unfit), foundJob(4, "Hollow Tree", unfit))

        #expect(try command(.requeue, [vela]).done == "Vela Robotics foi para a fila.")
        #expect(try command(.requeue, [vela, cedar]).done == "2 vagas foram para a fila.")
        #expect(try command(.requeue, [atlas]).done == "Atlas Grocery vai ser avaliada de novo.")
        #expect(try command(.requeue, [atlas, hollow]).done == "2 vagas vão ser avaliadas de novo.")
        #expect(try command(.markApplied, [vela]).done == "Vela Robotics saiu da lista.")
        #expect(try command(.markApplied, [vela, cedar]).done == "2 vagas saíram da lista.")
    }

    @Test func theResultsOfTheEngineSayWhichFailedAndWhy() throws {
        let jobs = [foundJob(1, "Atlas Grocery", unfit), foundJob(2, "Kite Freight"), foundJob(3, "Papaya Travel"),
                    foundJob(9, "Opal Dental")]
        let results = try JobResult.decode(Golden.data("requeue"))
        let failure = try #require(try JobsFailure(command(.requeue, [jobs[1], jobs[2], jobs[3]]), .success(
            Array(results.dropFirst()),
        ), phrasing()))

        #expect(failure.title == "3 de 3 vagas não foram para a fila")
        #expect(failure.message.split(separator: "\n") == [
            "Kite Freight, iOS Engineer: A vaga não fala de nenhuma das suas tecnologias.",
            "Papaya Travel, iOS Engineer: job #3 is QUEUED: requeue takes FAILED, GAP_PARTIAL, REVIEW_GEO, "
                + "SKIPPED_TEXTAREAS, SKIPPED_LOW_CONFIDENCE, REJECTED and approved SKIPPED_RULES jobs",
            "Opal Dental, iOS Engineer: job #9 not found",
        ])
        #expect(try JobsFailure(command(.requeue, [jobs[0]]), .success([results[0]]), phrasing()) == nil)
    }

    @Test func aFailureAgreesInNumber() throws {
        let refused = try JobResult.decode(resultsData([["id": 1, "error": "resume: typst failed"]]))
        let done = try JobResult.decode(resultsData([["id": 2]]))
        let vela = foundJob(1, "Vela Robotics")
        let title = { (action: JobAction, jobs: [[String: Any]], results: [JobResult]) in
            try JobsFailure(command(action, jobs), .success(results), phrasing())?.title
        }

        #expect(try title(.requeue, [vela], refused) == "A vaga não foi para a fila")
        #expect(try title(.requeue, [vela, foundJob(2, "Cedar Bank")], refused + done)
            == "1 de 2 vagas não foi para a fila")
        #expect(try title(.requeue, [foundJob(1, "Vela Robotics", unfit)], refused)
            == "A vaga não voltou para avaliação")
        #expect(try title(.markApplied, [vela], refused) == "A vaga não foi marcada")
    }

    @Test func aLongListOfFailuresIsCut() throws {
        let ids = Array(1 ... 30).map(Int64.init)
        let results = try JobResult.decode(resultsData(ids.map { ["id": $0, "error": "resume: typst failed"] }))
        let jobs = ids.map { foundJob($0, "Empresa \($0)") }
        let failure = try JobsFailure(command(.requeue, jobs), .success(results), phrasing())
        let lines = try #require(failure).message.split(separator: "\n")

        #expect(lines.count == 6)
        #expect(lines.last == "E mais 25.")
    }

    @Test func aLongReasonIsCut() throws {
        let results = try JobResult.decode(resultsData([["id": 1, "error": String(repeating: "typst ", count: 500)]]))
        let failure = try JobsFailure(
            command(.requeue, [foundJob(1, "Vela Robotics")]), .success(results), phrasing(),
        )

        #expect(try #require(failure).message.count < 200)
        #expect(failure?.message.hasPrefix("Vela Robotics, iOS Engineer: typst typst") == true)
    }

    @Test func aCommandThatDidNotRunIsExplained() throws {
        let error = EngineError.failed(exitCode: 1, output: "Error: master_cv.yaml: personal.email is missing")
        let failure = try JobsFailure(
            command(.requeue, [foundJob(1, "Vela Robotics")]), .failure(error), phrasing(),
        )

        #expect(failure == JobsFailure(
            title: "Não foi possível mandar para a fila", message: "Error: master_cv.yaml: personal.email is missing",
        ))
    }
}
