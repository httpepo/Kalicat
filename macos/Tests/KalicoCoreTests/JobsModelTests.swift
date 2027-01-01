import Foundation
@testable import KalicoCore
import Testing

@MainActor
struct JobsModelTests {
    private let folder: TemporaryFolder
    private let engine: EngineClient
    private let model: JobsModel

    init() throws {
        folder = try TemporaryFolder()
        let script = folder.url.appending(path: "job-engine")
        try write("""
        #!/bin/sh
        echo "$*" >> calls.log
        name="$1"
        if [ "$1 $2" = "jobs show" ]; then name="show-$3"; fi
        if [ -f "fail-$name" ]; then cat "fail-$name" >&2; exit 1; fi
        cat "$name.json"
        if [ -f "after-$name" ]; then . "./after-$name"; fi
        """, to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        engine = EngineClient(executable: script, home: folder.url)
        model = JobsModel(engine: engine, home: KalicoHome(folder: folder.url), pauseBeforeReading: {})
    }

    private func answer(_ command: String, _ data: Data) throws {
        try data.write(to: folder.url.appending(path: "\(command).json"))
    }

    private func list(_ jobs: [String: Any]...) throws {
        try answer("jobs", jobsData(jobs))
    }

    private var calls: [String] {
        let log = try? String(contentsOf: folder.url.appending(path: "calls.log"), encoding: .utf8)
        return (log ?? "").split(separator: "\n").map(String.init)
    }

    private let vela = foundJob(1, "Vela Robotics")
    private let cedar = foundJob(2, "Cedar Bank")
    private let tern = foundJob(3, "Tern Weather")
    private let queued: [String: Any] = ["status": "QUEUED", "group": "queue", "actions": ["mark_applied"]]
    private let mayHaveArrived: [String: Any] = ["status": "FAILED", "group": "failed", "after_submit": true]

    private func listMany(in model: JobsModel? = nil) async throws {
        let companies = ["Ana", "Bento", "Çoral", "Dado", "Brisa", "Eco"]
        try answer("jobs", jobsData(zip(1..., companies).map { foundJob($0, $1) }))
        await (model ?? self.model).refresh()
    }

    private func modelThatWaits() -> (model: JobsModel, goOn: () -> Void) {
        let (signals, signal) = AsyncStream<Void>.makeStream()
        let model = JobsModel(engine: engine, home: KalicoHome(folder: folder.url)) {
            for await _ in signals {}
        }
        return (model, { signal.finish() })
    }

    private func describe(_ job: FoundJob.ID, _ text: String) throws {
        try answer("show-\(job)", JSONSerialization.data(withJSONObject: [
            "schema": 1, "id": job, "workplace": "remote", "locations": ["Remote"], "salary": NSNull(),
            "description": text, "skills": ["matched": ["Swift"], "missing": [String]()], "summary": "",
        ]))
    }

    private func text(of job: FoundJob.ID) -> String? {
        try? model.details(of: job)?.get().description
    }

    @Test func aRefreshKeepsTheSelectionOfTheRowsStillThere() async throws {
        try list(vela, cedar, tern)
        await model.refresh()
        model.select(1)
        model.toggle(3)

        try list(foundJob(4, "Opal Dental"), vela, cedar, tern.merging(queued) { _, new in new })
        await model.refresh()

        #expect(model.rows.map(\.id) == [4, 1, 2])
        #expect(model.selection.ids == [1])
        #expect(model.position == 1)
    }

    @Test func theFirstJobOfEachGroupIsSelected() async throws {
        #expect(model.selection.ids.isEmpty)
        try list(vela, cedar, tern.merging(queued) { _, new in new })
        await model.refresh()
        #expect(model.selected.map(\.company) == ["Vela Robotics"])

        model.select(2)
        model.group = .needsYou
        #expect(model.selection.ids == [2])

        model.group = .queue
        #expect(model.selected.map(\.company) == ["Tern Weather"])

        model.group = .failed
        #expect(model.selected.isEmpty)
        #expect(model.position == nil)
    }

    @Test func aJobThatLeavesGivesItsPlaceToTheNext() async throws {
        try await listMany()
        model.select(3)

        try list(foundJob(1, "Ana"), foundJob(4, "Dado"), foundJob(6, "Eco"))
        await model.refresh()
        #expect(model.selection.ids == [4])

        model.select(6)
        try list(foundJob(1, "Ana"), foundJob(4, "Dado"))
        await model.refresh()
        #expect(model.selection.ids == [4])

        try list()
        await model.refresh()
        #expect(model.selection.ids.isEmpty)

        try await listMany()
        #expect(model.selection.ids == [1])
    }

    @Test func theArrowsStopAtTheEnds() async throws {
        try await listMany()

        model.move(by: 1)
        #expect(model.selection.ids == [2])
        #expect(model.position == 1)
        model.move(by: 100)
        #expect(model.selection.ids == [6])
        model.move(by: 1)
        #expect(model.selection.ids == [6])
        model.move(by: -100)
        #expect(model.selection.ids == [1])
    }

    @Test func shiftGrowsAndShrinksFromTheFirstRowTouched() async throws {
        try await listMany()
        model.select(4)

        model.move(by: -1, extending: true)
        model.move(by: -1, extending: true)
        #expect(model.selection.ids == [2, 3, 4])
        model.move(by: 1, extending: true)
        #expect(model.selection.ids == [3, 4])
        model.extendSelection(to: 6)
        #expect(model.selection.ids == [4, 5, 6])
        model.move(by: -1)
        #expect(model.selection.ids == [5])
    }

    @Test func commandAddsAndRemovesOneRowAndShiftGoesOnFromIt() async throws {
        try await listMany()
        model.select(1)
        model.extendSelection(to: 3)
        model.toggle(2)
        #expect(model.selection.ids == [1, 3])

        model.toggle(5)
        model.move(by: 1, extending: true)
        #expect(model.selection.ids == [1, 3, 5, 6])
        #expect(model.selected.map(\.id) == [1, 3, 5, 6])
    }

    @Test func removingARowLeavesTheCursorOnTheNextSelectedOne() async throws {
        try await listMany()
        model.select(1)
        model.extendSelection(to: 4)
        model.toggle(2)
        #expect(model.position == 2)
        model.toggle(4)
        #expect(model.position == 2)
        model.move(by: 1, extending: true)
        #expect(model.selection.ids == [1, 3, 4])
    }

    @Test func theDetailsAreThoseOfTheOnlyJobLeftInTheSelection() async throws {
        try await listMany()
        model.toggle(5)
        model.toggle(5)
        await model.readDetails()

        #expect(model.selected.map(\.id) == [1])
        #expect(model.position == 0)
        #expect(calls.dropFirst().first == "jobs show 1 --json")
    }

    @Test func oneJobIsAlwaysSelected() async throws {
        try await listMany()
        model.toggle(1)

        #expect(model.selection.ids == [1])
    }

    @Test func selectingAllKeepsThePlace() async throws {
        try await listMany()
        model.select(3)
        model.selectAll()
        #expect(model.selection.ids == [1, 2, 3, 4, 5, 6])
        #expect(model.position == 2)

        model.move(by: 1)
        #expect(model.selection.ids == [4])
    }

    @Test func aRangeStillGrowsWhenItsFirstRowLeft() async throws {
        try await listMany()
        model.select(2)
        model.extendSelection(to: 4)

        try list(foundJob(1, "Ana"), foundJob(3, "Çoral"), foundJob(4, "Dado"), foundJob(6, "Eco"))
        await model.refresh()
        #expect(model.selection.ids == [3, 4])
        model.move(by: 1, extending: true)
        #expect(model.selection.ids == [3, 4, 6])
    }

    @Test func typingGoesToTheNextCompanyWithThatName() async throws {
        try await listMany()

        model.select(companyStartingWith: "b")
        #expect(model.selected.map(\.company) == ["Bento"])
        model.select(companyStartingWith: "b")
        #expect(model.selected.map(\.company) == ["Brisa"])
        model.select(companyStartingWith: "br")
        #expect(model.selected.map(\.company) == ["Brisa"])
        model.select(companyStartingWith: "b")
        #expect(model.selected.map(\.company) == ["Bento"])
        model.select(companyStartingWith: "co")
        #expect(model.selected.map(\.company) == ["Çoral"])
        model.select(companyStartingWith: "x")
        #expect(model.selected.map(\.company) == ["Çoral"])
    }

    @Test func typingShowsTheJobsOfEveryGroupUntilTheTextIsErased() async throws {
        try list(vela, cedar.merging(queued) { _, new in new }, tern.merging(mayHaveArrived) { _, new in new })
        await model.refresh()
        model.group = .queue

        model.search = "r"
        #expect(model.isSearching)
        #expect(model.openGroup == nil)
        #expect(model.rows.map(\.id) == [1, 2, 3])
        #expect(model.sections.map(\.id) == [.needsDecision, .willBeSent, .mayHaveArrived])
        #expect(JobGroup.allCases.map { model.report?[$0].count } == [1, 1, 1, 0, 0])
        model.search = "ro"
        #expect(model.rows.map(\.id) == [1])
        #expect(model.selection.ids == [1])

        model.search = ""
        #expect(!model.isSearching)
        #expect(model.openGroup == .queue)
        #expect(model.rows.map(\.id) == [2])
        #expect(model.selection.ids == [2])
    }

    @Test func aSearchOfOnlySpacesLeavesTheGroupAsItIs() async throws {
        try await listMany()
        model.select(3)
        model.search = "  "

        #expect(!model.isSearching)
        #expect(model.openGroup == .needsYou)
        #expect(model.rows.count == 6)
        #expect(model.selection.ids == [3])
    }

    @Test func typingOpensTheFirstResult() async throws {
        try await listMany()
        model.select(4)
        model.extendSelection(to: 2)

        model.search = "a"
        #expect(model.rows.map(\.id) == [1, 3, 4, 5])
        #expect(model.selection.ids == [1])
        #expect(model.position == 0)

        model.move(by: 2)
        #expect(model.selection.ids == [4])
        model.search = "co"
        #expect(model.selected.map(\.company) == ["Çoral"])
    }

    @Test func aJobChosenInTheResultsStaysChosenInItsGroup() async throws {
        try await listMany()
        model.search = "a"
        model.move(by: 1)
        model.move(by: 1, extending: true)
        #expect(model.selection.ids == [3, 4])

        model.search = ""
        #expect(model.selection.ids == [3, 4])
        #expect(model.position == 3)
    }

    @Test func allTheResultsAreChosenAtOnce() async throws {
        try await listMany()
        model.search = "a"

        model.selectAll()
        #expect(model.selection.ids == [1, 3, 4, 5])
    }

    @Test func aTabEndsTheSearch() async throws {
        try list(vela, cedar.merging(queued) { _, new in new }, tern.merging(mayHaveArrived) { _, new in new })
        await model.refresh()
        model.search = "cedar"

        model.group = .failed
        #expect(model.search.isEmpty)
        #expect(model.openGroup == .failed)
        #expect(model.rows.map(\.id) == [3])
        #expect(model.selection.ids == [3])
    }

    @Test func aResultStaysChosenWhenItsOwnTabOpens() async throws {
        try list(vela, cedar.merging(queued) { _, new in new }, tern.merging(queued) { _, new in new })
        await model.refresh()

        model.search = "tern"
        model.group = .queue
        #expect(model.openGroup == .queue)
        #expect(model.rows.map(\.id) == [2, 3])
        #expect(model.selection.ids == [3])

        model.group = .needsYou
        model.group = .queue
        #expect(model.selection.ids == [2])
    }

    @Test func theTabThatWasOpenEndsTheSearchToo() async throws {
        try list(vela, cedar, tern.merging(queued) { _, new in new })
        await model.refresh()

        model.search = "tern"
        model.group = .needsYou
        #expect(model.search.isEmpty)
        #expect(model.openGroup == .needsYou)
        #expect(model.rows.map(\.id) == [1, 2])
        #expect(model.selection.ids == [1])

        model.search = "cedar"
        model.group = .needsYou
        #expect(model.selection.ids == [2])
    }

    @Test func aRefreshKeepsTheSearchAndTheJobsThatChangedGroup() async throws {
        try list(vela, cedar, tern)
        await model.refresh()
        model.search = "bank"

        try list(vela, cedar.merging(queued) { _, new in new }, foundJob(4, "Coral Bank"))
        await model.refresh()

        #expect(model.search == "bank")
        #expect(model.sections.map(\.id) == [.needsDecision, .willBeSent])
        #expect(model.rows.map(\.id) == [4, 2])
        #expect(model.selection.ids == [2])

        try list(vela, tern)
        await model.refresh()
        #expect(model.isSearching)
        #expect(model.rows.isEmpty)
        #expect(model.selection.ids.isEmpty)
    }

    @Test func aSearchThatFindsNothingSaysWhereItLooked() async throws {
        try await listMany()
        #expect(model.emptyTitle == JobGroup.needsYou.emptyTitle)
        #expect(model.emptyText == JobGroup.needsYou.emptyText)

        model.search = " Zebra "
        #expect(model.isSearching)
        #expect(model.sections.isEmpty && model.selected.isEmpty)
        #expect(model.selection.ids.isEmpty && model.position == nil)
        #expect(model.emptyTitle == "Nenhuma vaga com “Zebra”")
        #expect(model.emptyText
            == "A busca olha a empresa, o cargo e o lugar. As vagas já enviadas ficam em Candidaturas.")

        model.search = "ana"
        #expect(model.selection.ids == [1])
    }

    @Test func aLongSearchIsCutWhenItFindsNothing() async throws {
        try await listMany()
        model.search = String(repeating: "x", count: 40)
        #expect(model.emptyTitle == "Nenhuma vaga com “\(model.search)”")

        model.search += "x"
        #expect(model.emptyTitle == "Nenhuma vaga com “\(String(repeating: "x", count: 40))…”")
    }

    @Test func theCountOfTheSidebarDoesNotDependOnTheGroupOnScreen() async throws {
        #expect(model.needsYouCount == 0)

        try list(vela, cedar, tern.merging(queued) { _, new in new })
        await model.refresh()
        model.group = .queue
        #expect(model.needsYouCount == 2)
    }

    @Test func anOpenQuestionKeepsItsJobsWhenTheListChangesUnderIt() async throws {
        try list(vela, cedar)
        await model.refresh()
        await model.choose(.markApplied, for: model.jobs([1, 2]))
        let asked = try #require(model.asking)

        try list(cedar.merging(queued) { _, new in new })
        await model.refresh()
        #expect(model.isAsking)
        #expect(model.asking == asked)

        try answer("mark-applied", resultsData([["id": 1], ["id": 2]]))
        await model.perform(asked)
        #expect(calls.contains("mark-applied --json 1 2"))
    }

    @Test func onlyWhatMayDoHarmAsksFirst() async throws {
        try list(vela, cedar, tern.merging(mayHaveArrived) { _, new in new })
        try answer("requeue", resultsData([["id": 1], ["id": 2]]))
        await model.refresh()

        await model.choose(.requeue, for: model.jobs([1, 2]))
        #expect(!model.isAsking)
        #expect(calls.contains("requeue --json 1 2"))

        let before = calls
        await model.choose(.requeue, for: model.jobs([3]))
        #expect(model.asking?.jobs.map(\.id) == [3])
        model.isAsking = false
        await model.choose(.markApplied, for: model.jobs([1]))
        #expect(model.asking?.action == .markApplied)
        #expect(calls == before)
    }

    @Test func anActionNeedsEverySelectedJobToAcceptIt() async throws {
        try list(vela, cedar, tern.merging(["actions": ["mark_applied"]]) { _, new in new })
        await model.refresh()

        #expect(model.canTake(.act(.requeue), for: model.jobs([1, 2])))
        #expect(!model.canTake(.act(.requeue), for: model.jobs([1, 3])))
        #expect(model.canTake(.act(.markApplied), for: model.jobs([1, 3])))
        #expect(!model.canTake(.act(.markApplied), for: []))

        await model.choose(.requeue, for: model.jobs([1, 3]))
        #expect(calls == ["jobs --json --days 30"])
    }

    @Test func onlyAFewLinksOpenAtOnce() async throws {
        try answer("jobs", jobsData((1 ... 11).map { foundJob($0, "Empresa \($0)") } + [
            foundJob(12, "Sem link", ["link": ""]), foundJob(13, "Por e-mail", ["link": "jobs@example.com"]),
        ]))
        await model.refresh()

        #expect(model.jobs([1, 2]).links.map(\.absoluteString)
            == ["https://jobs.example.com/1", "https://jobs.example.com/2"])
        #expect(model.canTake(.open, for: model.jobs(Set(1 ... 10))))
        #expect(!model.canTake(.open, for: model.jobs(Set(1 ... 11))))
        #expect(!model.canTake(.open, for: model.jobs([12])))
        #expect(model.jobs([12, 13]).links.map(\.absoluteString) == ["mailto:jobs@example.com"])
    }

    @Test func theOthersGoThroughWhenSomeAreRefused() async throws {
        try list(vela, cedar, tern)
        await model.refresh()
        model.selectAll()
        try answer("requeue", resultsData([
            ["id": 1], ["id": 2, "status": "SKIPPED_RULES", "detail": "stale: posted 60h ago (> 48h)"],
            ["id": 3, "error": "resume: typst failed"],
        ]))
        try list(
            vela.merging(queued) { _, new in new },
            cedar.merging(["status": "SKIPPED_RULES", "group": "out"]) { _, new in new }, tern,
        )

        await model.choose(.requeue, for: model.selected)

        #expect(model.failure == JobsFailure(title: "2 de 3 vagas não foram para a fila", message: """
        Cedar Bank, iOS Engineer: A vaga foi publicada há mais tempo do que suas regras aceitam.
        Tern Weather, iOS Engineer: resume: typst failed
        """))
        #expect(model.report?[.queue].map(\.company) == ["Vela Robotics"])
        #expect(model.selection.ids == [3])
        #expect(model.running == nil)
    }

    @Test func nothingIsSaidWhenEveryJobGoesThrough() async throws {
        try list(vela)
        await model.refresh()
        try answer("requeue", resultsData([["id": 1]]))

        await model.choose(.requeue, for: model.jobs([1]))

        #expect(!model.isShowingFailure)
        #expect(calls == ["jobs --json --days 30", "requeue --json 1", "jobs --json --days 30"])
    }

    @Test func anActionSaysWhetherEveryJobWentThrough() async throws {
        try list(vela, cedar)
        await model.refresh()
        try answer("requeue", resultsData([["id": 1]]))
        #expect(await model.choose(.requeue, for: model.jobs([1])))

        try answer("requeue", resultsData([["id": 1, "error": "resume: typst failed"]]))
        #expect(await !model.choose(.requeue, for: model.jobs([1])))
        #expect(await !model.choose(.markApplied, for: model.jobs([1])))
        #expect(model.isAsking)
    }

    @Test func theDetailsOfTheSelectedJobAreReadAndThenThoseOfItsNeighbors() async throws {
        try await listMany()
        for job in 1 ... 6 {
            try describe(FoundJob.ID(job), "text \(job)")
        }
        model.select(2)
        #expect(model.details(of: 2) == nil)

        await model.readDetails()

        #expect(text(of: 2) == "text 2")
        #expect(calls.dropFirst() == ["jobs show 2 --json", "jobs show 3 --json", "jobs show 1 --json"])
        model.move(by: 1)
        #expect(text(of: 3) == "text 3")
    }

    @Test func aSelectionThatMovesOnIsNotRead() async throws {
        let (model, goOn) = modelThatWaits()
        try await listMany(in: model)
        try describe(6, "text 6")
        let passing = (1 ... 5).map { _ in
            let reading = Task { await model.readDetails() }
            model.move(by: 1)
            return reading
        }
        passing.forEach { $0.cancel() }
        let last = Task { await model.readDetails() }
        goOn()
        for reading in passing + [last] {
            await reading.value
        }

        #expect(calls.dropFirst() == ["jobs show 6 --json", "jobs show 5 --json"])
    }

    @Test func aListThatShrinksDuringThePauseIsReadAsItIsNow() async throws {
        let (model, goOn) = modelThatWaits()
        try await listMany(in: model)
        model.select(6)
        let reading = Task { await model.readDetails() }
        await Task.yield()
        try list(foundJob(1, "Ana"))
        await model.refresh()
        goOn()
        await reading.value

        #expect(calls.last == "jobs show 1 --json")
    }

    @Test func whatWasReadIsReadAgainOnlyWhenTheFilesChange() async throws {
        let database = folder.url.appending(path: "data/jobs.db")
        try write("one", to: database)
        try list(vela)
        try describe(1, "old text")
        await model.refresh()
        await model.readDetails()
        await model.readDetails()
        #expect(calls.filter { $0 == "jobs show 1 --json" }.count == 1)

        try write("another size", to: database)
        try describe(1, "new text")
        await model.readDetails()
        #expect(text(of: 1) == "new text")

        try write("skills: [Kotlin]", to: folder.url.appending(path: "config/master_cv.yaml"))
        await model.readDetails()
        #expect(calls.filter { $0 == "jobs show 1 --json" }.count == 3)
    }

    @Test func detailsThatFailSaySoAndAreReadAgain() async throws {
        try list(vela)
        await model.refresh()
        let failure = folder.url.appending(path: "fail-show-1")
        try write("Error: no job 1", to: failure)
        await model.readDetails()
        #expect(model.details(of: 1) == .failure(.failed(exitCode: 1, output: "Error: no job 1")))

        try FileManager.default.removeItem(at: failure)
        try describe(1, "text")
        await model.readDetails()
        #expect(text(of: 1) == "text")
    }

    @Test func detailsAlreadyReadStayWhenReadingThemAgainFails() async throws {
        try list(vela)
        try describe(1, "text")
        await model.refresh()
        await model.readDetails()
        try write("changed", to: folder.url.appending(path: "data/jobs.db"))
        try write("Error: database is locked", to: folder.url.appending(path: "fail-show-1"))
        await model.readDetails()

        #expect(text(of: 1) == "text")
    }

    @Test func thePaceOfTheQueueIsReadOnceForTheJobsInIt() async throws {
        try list(vela, cedar.merging(queued) { _, new in new }, tern.merging(queued) { _, new in new })
        try answer("settings", settingsData(least: 20, most: 40))
        await model.refresh()
        await model.readDetails()
        #expect(!calls.contains("settings show --json"))

        model.group = .queue
        await model.readDetails()
        model.move(by: 1)
        await model.readDetails()
        #expect(model.pace?.maxIntervalMinutes == 40)
        #expect(calls.filter { $0 == "settings show --json" }.count == 1)

        try answer("settings", settingsData(least: 5, most: 10))
        try write("application: {max_interval_minutes: 10}", to: folder.url.appending(path: "config/engine.yaml"))
        await model.readDetails()
        #expect(model.pace?.maxIntervalMinutes == 10)
    }

    @Test func severalJobsHaveNoDetailsToRead() async throws {
        try await listMany()
        model.selectAll()
        await model.readDetails()

        #expect(calls == ["jobs --json --days 30"])
    }

    @Test func aFailedRefreshKeepsTheListAndSaysWhy() async throws {
        try list(vela)
        await model.refresh()
        try write("Error: engine.yaml: bad port", to: folder.url.appending(path: "fail-jobs"))
        await model.refresh()

        #expect(model.reportError == .failed(exitCode: 1, output: "Error: engine.yaml: bad port"))
        #expect(model.rows.map(\.id) == [1])
        #expect(model.selection.ids == [1])

        try FileManager.default.removeItem(at: folder.url.appending(path: "fail-jobs"))
        await model.refresh()
        #expect(model.reportError == nil)
    }

    @Test func aChangeIsReadOnlyWhenTheListDoesNotHaveIt() async throws {
        let database = folder.url.appending(path: "data/jobs.db")
        try write("one", to: database)
        try list(vela)
        await model.refresh()
        await model.refreshIfChanged()
        #expect(calls.count == 1)

        try write("two jobs", to: database)
        try list(vela, cedar)
        await model.refreshIfChanged()
        #expect(calls.count == 2)
        #expect(model.rows.map(\.id) == [1, 2])
    }

    @Test func aChangeOfTheRulesIsReadToo() async throws {
        let rules = KalicoHome(folder: folder.url).url(of: .profileRules)
        try write("title_must_have_any: []", to: rules)
        try list(vela, cedar)
        await model.refresh()

        try write("title_must_have_any: [iOS]", to: rules)
        try list(vela)
        await model.refreshIfChanged()

        #expect(model.rows.map(\.id) == [1])
    }

    @Test func aChangeThatLandsDuringAReadIsReadNext() async throws {
        try write("one", to: folder.url.appending(path: "data/jobs.db"))
        try list(vela)
        try write("echo more >> data/jobs.db", to: folder.url.appending(path: "after-jobs"))
        await model.refresh()
        try list(vela, cedar)

        await model.refreshIfChanged()

        #expect(model.rows.map(\.id) == [1, 2])
    }
}
