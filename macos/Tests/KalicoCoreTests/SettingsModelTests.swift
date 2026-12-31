import Foundation
@testable import KalicoCore
import Testing

@MainActor
struct SettingsModelTests {
    private nonisolated static let changes: [SettingChange] = [
        .applicationsPerDay(21), .minutesBetweenApplications(25 ... 45), .companyCooldownDays(130),
        .keepsTheMacAwake(false), .macAlerts(false), .emailAlerts(false), .modelAddress("http://127.0.0.1:9000"),
        .model("Qwen3-14B-4bit"), .answerTimeout(seconds: 360), .rerankerAddress("http://127.0.0.1:8080"),
        .chrome(path: "/Applications/Chromium.app/Contents/MacOS/Chromium"),
    ]

    private let fake: FakeSettings

    init() throws {
        fake = try FakeSettings()
    }

    private func model(calm: Duration = .milliseconds(50)) async throws -> SettingsModel {
        let model = SettingsModel(engine: fake.engine, home: fake.home, calm: calm)
        await model.refresh()
        try #require(model.settings != nil)
        return model
    }

    private func wait(until isDone: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(30)
        while !isDone() {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test(arguments: changes)
    func whatTheScreenShowsAtOnceIsWhatTheEngineAnswers(_ change: SettingChange) async throws {
        let model = try await model()
        let before = model.settings

        model.change(change)
        let shown = model.settings
        #expect(shown != before)
        try await wait { !model.hasUnsavedWork }

        #expect(model.settings == shown)
        #expect(model.refusal == nil)
        #expect(fake.changes.count == 1)
    }

    @Test func quickStepsOnOneControlBecomeOneCall() async throws {
        let model = try await model()

        for count in 21 ... 25 {
            model.change(.applicationsPerDay(count))
        }
        try await wait { !model.hasUnsavedWork }

        #expect(fake.changes == ["application.max_per_day=25"])
    }

    @Test func stepsTakenDuringACallBecomeOneMore() async throws {
        let model = try await model()
        try fake.hold("set")
        model.change(.applicationsPerDay(21))
        try await wait { fake.changes.count == 1 }

        model.change(.applicationsPerDay(22))
        model.change(.applicationsPerDay(23))
        #expect(model.settings?.application.maxPerDay == 23)
        try fake.release("set")
        try await wait { !model.hasUnsavedWork }

        #expect(fake.changes == ["application.max_per_day=21", "application.max_per_day=23"])
        #expect(model.settings?.application.maxPerDay == 23)
    }

    @Test func eachControlHasItsOwnCall() async throws {
        let model = try await model()

        model.change(.applicationsPerDay(21))
        model.change(.minutesBetweenApplications(25 ... 40))
        try await wait { !model.hasUnsavedWork }

        #expect(fake.changes == [
            "application.max_per_day=21", "application.min_interval_minutes=25 application.max_interval_minutes=40",
        ])
    }

    @Test func aRefusedChangeGoesBackAndTheOthersStay() async throws {
        try fake.refuse("llm.base_url=ftp:", "engine.yaml: llm.base_url must be a web address")
        let model = try await model()

        model.change(.modelAddress("ftp:"))
        model.change(.keepsTheMacAwake(false))
        #expect(model.settings?.model.baseUrl == "ftp:")
        try await wait { !model.hasUnsavedWork }

        #expect(model.settings?.model.baseUrl == "http://127.0.0.1:8000")
        #expect(model.settings?.application.keepAwake == false)
        #expect(model.refusal == SettingsModel.Refusal(
            change: .modelAddress("ftp:"),
            error: .failed(exitCode: 1, output: "Error: engine.yaml: llm.base_url must be a web address"),
        ))

        model.change(.modelAddress("http://127.0.0.1:9000"))
        #expect(model.refusal == nil)
    }

    @Test func aRefusalOfAValueAlreadyChangedAgainIsNotShown() async throws {
        try fake.refuse("application.company_cooldown_days=80", "below 90")
        let model = try await model()
        try fake.hold("set")
        model.change(.companyCooldownDays(80))
        try await wait { fake.changes.count == 1 }

        model.change(.companyCooldownDays(100))
        try fake.release("set")
        try await wait { !model.hasUnsavedWork }

        #expect(model.settings?.application.companyCooldownDays == 100)
        #expect(model.refusal == nil)
    }

    @Test func aFileChangedOutsideTheAppIsReadAgain() async throws {
        let model = try await model()
        let following = Task { await model.followFile() }
        defer { following.cancel() }
        try await Task.sleep(for: .milliseconds(300))

        try fake.edit(#""max_per_day":20"#, into: #""max_per_day":12"#)
        try await wait { model.settings?.application.maxPerDay == 12 }

        #expect(fake.changes.isEmpty)
    }

    @Test func settingsThatCannotBeReadSayWhyAndComeBack() async throws {
        try fake.refuse("show", "engine.yaml: line 3: mapping values are not allowed")
        let model = SettingsModel(engine: fake.engine, home: fake.home)
        await model.refresh()
        #expect(model.settings == nil)
        #expect(model.readError == .failed(
            exitCode: 1, output: "Error: engine.yaml: line 3: mapping values are not allowed",
        ))

        try fake.accept("show")
        await model.refresh()
        #expect(model.readError == nil)
        #expect(model.settings != nil)
    }

    @Test func leavingSendsWhatIsWaiting() async throws {
        let model = try await model(calm: .seconds(3600))
        model.change(.applicationsPerDay(21))
        #expect(fake.changes.isEmpty)

        await model.finish()
        #expect(fake.changes == ["application.max_per_day=21"])

        let before = fake.calls
        await model.finish()
        #expect(fake.calls == before)
    }

    @Test func leavingSendsTheAddressStillBeingTyped() async throws {
        let model = try await model(calm: .seconds(3600))
        #expect(!model.hasUnsavedWork)
        model.typed = .modelAddress("http://127.0.0.1:9000")
        #expect(model.hasUnsavedWork)

        await model.finish()
        #expect(fake.changes.isEmpty)

        await model.leave()
        #expect(fake.changes == ["llm.base_url=http://127.0.0.1:9000"])
        #expect(!model.hasUnsavedWork)
    }

    @Test func anotherChangeKeepsTheAddressStillBeingTyped() async throws {
        let model = try await model(calm: .seconds(3600))
        model.typed = .rerankerAddress("http://127.0.0.1:8080")
        model.change(.applicationsPerDay(21))
        #expect(model.typed == .rerankerAddress("http://127.0.0.1:8080"))

        model.change(.rerankerAddress(""))
        #expect(model.typed == nil)
    }
}
