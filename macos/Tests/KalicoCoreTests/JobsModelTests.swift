import Foundation
@testable import KalicoCore
import Testing

@MainActor
struct JobsModelTests {
    private let folder: TemporaryFolder
    private let model: JobsModel

    init() throws {
        folder = try TemporaryFolder()
        let engine = folder.url.appending(path: "job-engine")
        try write("""
        #!/bin/sh
        echo "$*" >> calls.log
        if [ -f "fail-$1" ]; then cat "fail-$1" >&2; exit 1; fi
        cat "$1.json"
        if [ -f "after-$1" ]; then . "./after-$1"; fi
        """, to: engine)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: engine.path)
        model = JobsModel(
            engine: EngineClient(executable: engine, home: folder.url), home: KalicoHome(folder: folder.url),
        )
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

    @Test func aRefreshKeepsTheSelectionOfTheRowsStillThere() async throws {
        try list(vela, cedar, tern)
        await model.refresh()
        model.selection = [1, 3]

        try list(foundJob(4, "Opal Dental"), vela, cedar, tern.merging(queued) { _, new in new })
        await model.refresh()

        #expect(model.rows.map(\.id) == [4, 1, 2])
        #expect(model.selection == [1])
    }

    @Test func anotherGroupStartsWithNothingSelected() async throws {
        try list(vela, cedar.merging(queued) { _, new in new })
        await model.refresh()
        model.selection = [1]

        model.group = .needsYou
        #expect(model.selection == [1])

        model.group = .queue
        #expect(model.selection.isEmpty)
        #expect(model.rows.map(\.company) == ["Cedar Bank"])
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

        #expect(model.canPerform(.requeue, on: model.jobs([1, 2])))
        #expect(!model.canPerform(.requeue, on: model.jobs([1, 3])))
        #expect(model.canPerform(.markApplied, on: model.jobs([1, 3])))
        #expect(!model.canPerform(.markApplied, on: []))
    }

    @Test func theOthersGoThroughWhenSomeAreRefused() async throws {
        try list(vela, cedar, tern)
        await model.refresh()
        model.selection = [1, 2, 3]
        try answer("requeue", resultsData([
            ["id": 1], ["id": 2, "status": "SKIPPED_RULES", "detail": "salary below floor"],
            ["id": 3, "error": "resume: typst failed"],
        ]))
        try list(
            vela.merging(queued) { _, new in new },
            cedar.merging(["status": "SKIPPED_RULES", "group": "out"]) { _, new in new }, tern,
        )

        await model.choose(.requeue, for: model.jobs(model.selection))

        #expect(model.failure == JobsFailure(title: "2 de 3 vagas não foram para a fila", message: """
        Cedar Bank, iOS Engineer: fora das suas regras (salary below floor)
        Tern Weather, iOS Engineer: resume: typst failed
        """))
        #expect(model.report?[.queue].map(\.company) == ["Vela Robotics"])
        #expect(model.selection == [3])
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

    @Test func aFailedRefreshKeepsTheListAndSaysWhy() async throws {
        try list(vela)
        await model.refresh()
        model.selection = [1]
        try write("Error: engine.yaml: bad port", to: folder.url.appending(path: "fail-jobs"))
        await model.refresh()

        #expect(model.reportError == .failed(exitCode: 1, output: "Error: engine.yaml: bad port"))
        #expect(model.rows.map(\.id) == [1])
        #expect(model.selection == [1])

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
