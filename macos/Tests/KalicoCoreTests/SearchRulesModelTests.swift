import Foundation
@testable import KalicoCore
import Testing

@MainActor
struct SearchRulesModelTests {
    private let folder: TemporaryFolder
    private let model: SearchRulesModel

    init() throws {
        folder = try TemporaryFolder()
        let engine = folder.url.appending(path: "job-engine")
        try write("""
        #!/bin/sh
        echo "$*" >> calls.log
        while [ -e "hold-$2" ]; do sleep 0.01; done
        if [ -e "refuse-$2" ]; then echo "Error: $(cat "refuse-$2")" >&2; exit 1; fi
        if [ "$2" = set ]; then cat > request.json; { printf '{"schema":1,'; tail -c +2 request.json; } > rules.json; fi
        cat rules.json
        """, to: engine)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: engine.path)
        model = SearchRulesModel(
            engine: EngineClient(executable: engine, home: folder.url), home: KalicoHome(folder: folder.url),
        )
        try store(["Swift", "iOS"])
    }

    private func store(_ terms: [String]) throws {
        let rules: [String: Any] = [
            "schema": 1, "terms": terms,
            "places": [
                ["id": "remote:Brazil", "kind": "remote", "name": "Brazil", "is_on": true],
                ["id": "onsite:Curitiba", "kind": "onsite", "name": "Curitiba", "is_on": false],
            ],
            "monthly_salary": [
                ["currency": "BRL", "amount": 13000, "is_required": true],
                ["currency": "USD", "amount": 0, "is_required": false],
            ],
        ]
        try JSONSerialization.data(withJSONObject: rules).write(to: file("rules.json"))
    }

    private func file(_ name: String) -> URL {
        folder.url.appending(path: name)
    }

    private var calls: [String] {
        let log = try? String(contentsOf: file("calls.log"), encoding: .utf8)
        return (log ?? "").split(separator: "\n").map(String.init)
    }

    private func waitForCall(_ call: String, times: Int = 1) async throws {
        while calls.count(where: { $0 == call }) < times {
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test func theEngineGetsTheWholeRulesWithTheChange() async throws {
        await model.refresh()
        #expect(model.isLoaded)
        #expect(!model.hasChanges)

        model.draft.add("visionOS")
        model.draft.places[1].isOn = true
        model.draft.monthlySalary[1].amount = 6000
        #expect(model.hasChanges)
        await model.save()

        #expect(!model.hasChanges)
        #expect(model.refusal == nil)
        let sent = try JSONSerialization.jsonObject(with: Data(contentsOf: file("request.json"))) as? NSDictionary
        #expect(sent == [
            "terms": ["Swift", "iOS", "visionOS"],
            "places": [
                ["id": "remote:Brazil", "kind": "remote", "name": "Brazil", "is_on": true],
                ["id": "onsite:Curitiba", "kind": "onsite", "name": "Curitiba", "is_on": true],
            ],
            "monthly_salary": [
                ["currency": "BRL", "amount": 13000, "is_required": true],
                ["currency": "USD", "amount": 6000, "is_required": false],
            ],
        ])
    }

    @Test func nothingIsWrittenWithoutAChange() async throws {
        await model.save()
        await model.refresh()
        await model.save()
        model.draft.terms.removeLast()
        model.draft.add("iOS")
        await model.save()

        #expect(calls == ["rules show --json"])
    }

    @Test func aSearchWithoutTermsWaitsForOne() async throws {
        await model.refresh()
        model.draft.terms = []
        await model.save()
        #expect(calls == ["rules show --json"])

        model.draft.add("Swift")
        await model.save()
        #expect(calls.last == "rules set --json")
        #expect(model.draft.terms == ["Swift"])
    }

    @Test func aRefusedChangeStaysUntilItIsDiscardedAndTheReasonUntilTheNextOne() async throws {
        await model.refresh()
        try write("profile_rules.yaml: read-only file", to: file("refuse-set"))
        model.draft.terms = ["Kotlin"]
        await model.save()

        let error = EngineError.failed(exitCode: 1, output: "Error: profile_rules.yaml: read-only file")
        #expect(model.refusal == SearchRulesModel.Refusal(rules: model.draft, error: error))
        #expect(model.draft.terms == ["Kotlin"])

        model.discardChanges()
        #expect(model.refusal?.rules.terms == ["Kotlin"])
        #expect(model.draft.terms == ["Swift", "iOS"])
        #expect(!model.hasChanges)

        try FileManager.default.removeItem(at: file("refuse-set"))
        model.draft.add("visionOS")
        model.saveSoon()
        #expect(model.refusal == nil)
        await model.save()
        #expect(model.draft.terms == ["Swift", "iOS", "visionOS"])
        #expect(!model.hasChanges)
    }

    @Test func quickChangesEndWithTheLastOne() async throws {
        await model.refresh()
        try write("", to: file("hold-set"))
        model.draft.add("a")
        let first = Task { await model.save() }
        try await waitForCall("rules set --json")
        model.draft.add("b")
        let second = Task { await model.save() }
        model.draft.add("c")
        let third = Task { await model.save() }
        await Task.yield()
        try FileManager.default.removeItem(at: file("hold-set"))
        for save in [first, second, third] {
            await save.value
        }

        #expect(model.draft.terms == ["Swift", "iOS", "a", "b", "c"])
        #expect(!model.hasChanges)
        #expect(calls.count { $0 == "rules set --json" } == 2)
    }

    @Test func aSeriesOfStepsIsSavedOnceWhenItStops() async throws {
        await model.refresh()
        for amount in [9000, 9500, 10000] {
            model.draft.monthlySalary[0].amount = amount
            model.saveSoon()
        }
        try await waitForCall("rules set --json")
        await model.refresh()

        #expect(model.draft.monthlySalary[0].amount == 10000)
        #expect(!model.hasChanges)
        #expect(calls.count { $0 == "rules set --json" } == 1)
    }

    private func sentRules() throws -> SearchRules {
        try .decode(Data(contentsOf: file("rules.json")))
    }

    @Test func thePayBeingTypedWaitsAndTheRestIsSaved() async throws {
        await model.refresh()
        model.payBeingTyped = "BRL"
        model.draft.monthlySalary[0].amount = 1
        model.saveSoon()
        await model.save()
        #expect(calls == ["rules show --json"])

        model.draft.places[1].isOn = true
        model.draft.monthlySalary[1].amount = 6000
        await model.save()
        #expect(try sentRules().places.map(\.isOn) == [true, true])
        #expect(try sentRules().monthlySalary.map(\.amount) == [13000, 6000])
        #expect(model.draft.monthlySalary.map(\.amount) == [1, 6000])
        #expect(model.hasUnsavedWork)

        model.draft.monthlySalary[0].amount = 15000
        model.payBeingTyped = nil
        await model.save()
        #expect(try sentRules().monthlySalary.map(\.amount) == [15000, 6000])
        #expect(!model.hasUnsavedWork)
    }

    @Test func leavingSavesThePayStillBeingTyped() async throws {
        await model.refresh()
        model.payBeingTyped = "BRL"
        model.draft.monthlySalary[0].amount = 15000
        #expect(model.hasUnsavedWork)
        await model.leave()

        #expect(try sentRules().monthlySalary[0].amount == 15000)
        #expect(!model.hasUnsavedWork)
    }

    @Test func aRefusedPlaceGoesBackWithoutThePayBeingTyped() async throws {
        await model.refresh()
        try write("profile_rules.yaml: read-only file", to: file("refuse-set"))
        model.payBeingTyped = "BRL"
        model.draft.monthlySalary[0].amount = 15
        model.draft.places[1].isOn = true
        await model.save()
        #expect(model.isRefused)

        model.discardChanges()
        model.saveSoon()
        #expect(model.draft.places.map(\.isOn) == [true, false])
        #expect(model.draft.monthlySalary[0].amount == 15)
        #expect(model.refusal?.rules.monthlySalary[0].amount == 13000)
    }

    @Test func aRefusedPayGoesBackWithoutTheRest() async throws {
        await model.refresh()
        model.payBeingTyped = "BRL"
        model.draft.monthlySalary[0].amount = 0
        model.draft.places[1].isOn = true
        await model.save()

        try write("salary_floor: BRL is required", to: file("refuse-set"))
        model.payBeingTyped = nil
        await model.save()
        #expect(model.isRefused)
        model.discardChanges()
        #expect(model.draft.places.map(\.isOn) == [true, true])
        #expect(model.draft.monthlySalary[0].amount == 13000)
    }

    @Test func aFileChangedOutsideKeepsThePayBeingTyped() async throws {
        await model.refresh()
        model.payBeingTyped = "BRL"
        model.draft.monthlySalary[0].amount = 15000
        try store(["Go"])
        await model.refresh()

        #expect(model.draft.terms == ["Go"])
        #expect(model.draft.monthlySalary[0].amount == 15000)
    }

    @Test func leavingSavesTheTermStillBeingTyped() async throws {
        await model.refresh()
        #expect(!model.hasUnsavedWork)
        model.newTerm = "  "
        #expect(!model.hasUnsavedWork)

        model.newTerm = "visionOS"
        #expect(model.hasUnsavedWork)
        await model.leave()

        #expect(model.draft.terms == ["Swift", "iOS", "visionOS"])
        #expect(model.newTerm.isEmpty)
        #expect(!model.hasUnsavedWork)
    }

    @Test func aFileChangedOutsideShowsUnlessThereAreChanges() async throws {
        await model.refresh()
        try store(["Go"])
        await model.refresh()
        #expect(model.draft.terms == ["Go"])

        model.draft.add("Rust")
        try store(["C"])
        await model.refresh()
        #expect(model.draft.terms == ["Go", "Rust"])
        #expect(model.hasChanges)
    }

    @Test func rulesThatDoNotOpenSayWhy() async throws {
        try write("profile_rules.yaml: line 3", to: file("refuse-show"))
        await model.refresh()
        #expect(model.error == .failed(exitCode: 1, output: "Error: profile_rules.yaml: line 3"))
        #expect(!model.isLoaded)

        try FileManager.default.removeItem(at: file("refuse-show"))
        await model.refresh()
        #expect(model.error == nil)
        #expect(model.isLoaded)
    }

    @Test func aChangeOutsideTheAppIsNoticed() async throws {
        let model = model
        let following = Task { await model.followFile() }
        defer { following.cancel() }
        try await waitForCall("rules show --json")
        try await Task.sleep(for: .milliseconds(300))
        try store(["Go"])
        try write("edited", to: file("config/profile_rules.yaml"))
        while model.draft.terms != ["Go"] {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(!model.hasChanges)
    }
}
