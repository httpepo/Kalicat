import Foundation
@testable import KalicoCore
import Testing

@MainActor
private final class Actions {
    var copied: [URL] = []
    var turnedOn = 0
    var refusal: EngineError?

    func copy(_ folder: URL) throws(EngineError) {
        if let refusal {
            throw refusal
        }
        copied.append(folder)
    }

    func turnOn() throws(EngineError) {
        if let refusal {
            throw refusal
        }
        turnedOn += 1
    }
}

@MainActor
struct OnboardingModelTests {
    private let fake: FakeSetup
    private let project: URL
    private let examples = URL(filePath: "/Applications/Kalicat.app/Contents/Resources", directoryHint: .isDirectory)
    private let actions = Actions()
    private let refusal = EngineError.failed(exitCode: 1, output: "Error: disk full")

    init() throws {
        fake = try FakeSetup()
        project = try fake.project("Projetos/kalicat")
    }

    private func onboarding(finding folder: URL?) -> OnboardingModel {
        OnboardingModel(
            engine: fake.engine, home: fake.home, foundFolder: folder, examples: examples,
            bringData: { [actions] folder throws(EngineError) in try actions.copy(folder) },
            turnOn: { [actions] () throws(EngineError) in try actions.turnOn() },
        )
    }

    private func onboarding(at number: Int?) async throws -> OnboardingModel {
        let model = onboarding(finding: project)
        while model.step.number != number {
            await model.advance()
            try #require(model.failure == nil)
        }
        return model
    }

    private func answers(of model: OnboardingModel) throws -> OnboardingAnswers {
        switch model.step {
        case let .model(answers), let .mail(answers), let .search(answers), let .summary(answers, _): answers
        case .hello, .source, .running: try #require(nil)
        }
    }

    private func summary(of model: OnboardingModel) throws -> OnboardingSummary {
        guard case let .summary(answers, checks) = model.step else { return try #require(nil) }
        return answers.summary(checks)
    }

    @Test func theStepsComeInOrderAndGoBackTheSameWay() async throws {
        let model = onboarding(finding: project)
        var numbers: [Int?] = [model.step.number]
        #expect(!model.canGoBack)
        for _ in 0 ..< 5 {
            await model.advance()
            numbers.append(model.step.number)
        }
        for _ in 0 ..< 5 {
            model.goBack()
            numbers.append(model.step.number)
        }

        #expect(numbers == [nil, 1, 2, 3, 4, 5, 4, 3, 2, 1, nil])
        #expect(actions.turnedOn == 0)
    }

    @Test func theFolderFoundOnThisMacIsTheFirstChoice() {
        let found = onboarding(finding: project)
        #expect(found.source == .found)
        #expect(found.sources == [.found, .other, .examples])

        let nothing = onboarding(finding: nil)
        #expect(nothing.source == .examples)
        #expect(nothing.sources == [.other, .examples])
    }

    @Test func theArrowsStopAtTheEnds() {
        let model = onboarding(finding: project)
        model.moveChoice(by: -1)
        #expect(model.source == .found)
        model.moveChoice(by: 1)
        model.moveChoice(by: 1)
        model.moveChoice(by: 1)
        #expect(model.source == .examples)
    }

    @Test func theChosenFolderIsTheOneCopied() async throws {
        let other = try fake.project("Backup/kalicat")
        for (choose, folder) in [
            ({ _ in }, project), ({ $0.use(other) }, other), ({ $0.choose(.examples) }, examples),
        ] as [((OnboardingModel) -> Void, URL)] {
            let model = onboarding(finding: project)
            await model.advance()
            choose(model)
            await model.advance()
            #expect(actions.copied.last == folder)
        }
    }

    @Test func aFolderHasToBeChosenBeforeItIsCopied() async throws {
        let model = onboarding(finding: project)
        await model.advance()
        model.choose(.other)
        await model.advance()

        #expect(model.isChoosingFolder)
        #expect(model.step.number == 1)
        #expect(actions.copied.isEmpty)
    }

    @Test func aFolderWithoutAResumeIsRefusedBeforeTheCopy() async throws {
        let model = onboarding(finding: project)
        await model.advance()
        model.use(project.appending(path: "config"))

        #expect(model.failure == .init(moment: .choosing, reason: .noResume))
        #expect(model.source == .other)
        #expect(model.otherFolder == nil)

        try model.use(fake.project("Novo", resume: "master_cv.example.yaml"))
        #expect(model.failure == nil)
        #expect(model.otherFolder != nil)
    }

    @Test func aFailedCopyStaysThereAndCanBeTriedAgain() async throws {
        let model = onboarding(finding: project)
        await model.advance()
        actions.refusal = refusal
        await model.advance()

        #expect(model.failure == .init(moment: .copying, reason: refusal))
        #expect(model.step.number == 1)
        #expect(model.canChooseSource)
        #expect(!model.isWorking)

        actions.refusal = nil
        await model.advance()
        #expect(model.failure == nil)
        #expect(model.step.number == 2)
    }

    @Test func dataWithAnErrorIsReadAgainWithoutAnotherCopy() async throws {
        try fake.refuse("settings-show", "engine.yaml: line 3")
        let model = onboarding(finding: project)
        await model.advance()
        await model.advance()

        #expect(model.failure?.moment == .reading)
        #expect(model.failure?.reason == .failed(exitCode: 1, output: "Error: engine.yaml: line 3"))
        #expect(model.hasData)

        try fake.accept("settings-show")
        await model.advance()
        #expect(model.step.number == 2)
        #expect(actions.copied == [project])
    }

    @Test func theDataIsCopiedOnlyOnce() async throws {
        let model = try await onboarding(at: 2)
        model.goBack()
        #expect(!model.canChooseSource)
        model.choose(.examples)
        #expect(model.source == .found)
        await model.advance()

        #expect(model.step.number == 2)
        #expect(actions.copied == [project])
    }

    @Test func goingBackKeepsWhatWasTyped() async throws {
        let model = try await onboarding(at: 4)
        let answers = try answers(of: model)
        answers.key = "omlx-key"
        answers.address = "outra@vagas.dev"
        answers.password = "app password"
        answers.newTerm = "visionOS"
        answers.applicationsPerDay = 12
        answers.search.draft.places[1].isOn = true
        while model.canGoBack {
            model.goBack()
        }
        while model.step.number != 4 {
            await model.advance()
        }

        let kept = try self.answers(of: model)
        #expect(kept.key == "omlx-key")
        #expect(kept.address == "outra@vagas.dev")
        #expect(kept.password == "app password")
        #expect(kept.newTerm == "visionOS")
        #expect(kept.applicationsPerDay == 12)
        #expect(kept.search.draft.places.map(\.isOn) == [true, true])
    }

    @Test func onlyWhatChangedIsWritten() async throws {
        let untouched = try await onboarding(at: 5)
        #expect(!fake.calls.contains { $0.contains(" set ") })

        untouched.goBack()
        try answers(of: untouched).applicationsPerDay = 12
        await untouched.advance()
        #expect(fake.calls.filter { $0.contains(" set ") } == ["settings set --json application.max_per_day=12"])

        untouched.goBack()
        try answers(of: untouched).search.draft.places[1].isOn = true
        await untouched.advance()
        #expect(fake.calls.filter { $0.contains(" set ") }.dropFirst() == ["rules set --json"])
        #expect(untouched.step.number == 5)
    }

    @Test func aWordTypedWithoutReturnCounts() async throws {
        let model = try await onboarding(at: 4)
        let answers = try answers(of: model)
        answers.search.draft.terms = []
        #expect(answers.searchGap == .terms)
        #expect(!model.canAdvance)

        answers.newTerm = "visionOS"
        #expect(model.canAdvance)
        await model.advance()
        #expect(try fake.text("rules.json").contains(#""terms":["visionOS"]"#))
        #expect(answers.newTerm.isEmpty)
    }

    @Test func refusedRulesStayOnScreenUntilTheyAreUndone() async throws {
        let model = try await onboarding(at: 4)
        let answers = try answers(of: model)
        try fake.refuse("rules-set", "profile_rules.yaml: read-only file")
        answers.search.draft.terms = ["Kotlin"]
        answers.applicationsPerDay = 12
        await model.advance()

        #expect(model.failure?.moment == .saving)
        #expect(model.step.number == 4)
        #expect(answers.search.draft.terms == ["Kotlin"])

        model.undoSearchChanges()
        #expect(model.failure == nil)
        #expect(answers.search.draft.terms == ["Swift", "iOS"])
        #expect(answers.applicationsPerDay == 20)
        await model.advance()
        #expect(model.step.number == 5)
    }

    @Test func turningOnEndsTheSteps() async throws {
        let model = try await onboarding(at: 5)
        actions.refusal = refusal
        await model.advance()
        #expect(model.failure == .init(moment: .turningOn, reason: refusal))
        #expect(model.step.number == 5)

        actions.refusal = nil
        await model.advance()
        guard case .running = model.step else {
            Issue.record("the last step is \(model.step)")
            return
        }
        #expect(actions.turnedOn == 1)
        #expect(!model.canGoBack)
    }

    @Test func kalicatDoesNotTurnOnWithoutWhatItNeeds() async throws {
        try fake.models(.unreachable)
        let model = try await onboarding(at: 5)
        #expect(!model.canAdvance)
        await model.advance()

        #expect(actions.turnedOn == 0)
        #expect(model.step.number == 5)
    }
}
