import Foundation
import Observation

@MainActor
@Observable
public final class OnboardingModel {
    public enum Source: CaseIterable, Sendable {
        case found
        case other
        case examples
    }

    public enum Step {
        case hello
        case source
        case model(OnboardingAnswers)
        case mail(OnboardingAnswers)
        case search(OnboardingAnswers)
        case summary(OnboardingAnswers, OnboardingAnswers.Checks)
        case running

        public var number: Int? {
            switch self {
            case .hello, .running: nil
            case .source: 1
            case .model: 2
            case .mail: 3
            case .search: 4
            case .summary: 5
            }
        }
    }

    public struct Failure: Error, Equatable, Sendable {
        public enum Moment: Sendable {
            case choosing
            case copying
            case reading
            case saving
            case turningOn
        }

        public let moment: Moment
        public let reason: EngineError
    }

    public private(set) var step = Step.hello
    public private(set) var source: Source
    public private(set) var otherFolder: URL?
    public private(set) var hasData = false
    public private(set) var isWorking = false
    public private(set) var failure: Failure?
    public var isChoosingFolder = false
    private var answers: OnboardingAnswers?

    public let foundFolder: URL?
    @ObservationIgnored private let examples: URL
    @ObservationIgnored private let engine: EngineClient
    @ObservationIgnored private let home: KalicoHome
    @ObservationIgnored private let bringData: @MainActor (URL) async throws(EngineError) -> Void
    @ObservationIgnored private let turnOn: @MainActor () async throws(EngineError) -> Void

    public init(
        engine: EngineClient,
        home: KalicoHome,
        foundFolder: URL?,
        examples: URL,
        bringData: @escaping @MainActor (URL) async throws(EngineError) -> Void,
        turnOn: @escaping @MainActor () async throws(EngineError) -> Void,
    ) {
        self.engine = engine
        self.home = home
        self.foundFolder = foundFolder
        self.examples = examples
        self.bringData = bringData
        self.turnOn = turnOn
        source = foundFolder == nil ? .examples : .found
    }

    public var sources: [Source] {
        Source.allCases.filter { $0 != .found || foundFolder != nil }
    }

    public var canChooseSource: Bool {
        !hasData && !isWorking
    }

    public var canAdvance: Bool {
        guard !isWorking else { return false }
        return switch step {
        case .hello, .source, .model, .mail: true
        case let .search(answers): answers.searchGap == nil
        case let .summary(answers, checks): answers.summary(checks).canTurnOn
        case .running: false
        }
    }

    public var canGoBack: Bool {
        !isWorking && previousStep != nil
    }

    public func choose(_ source: Source) {
        guard canChooseSource else { return }
        self.source = source
        failure = nil
    }

    public func moveChoice(by offset: Int) {
        let sources = sources
        guard let index = sources.firstIndex(of: source), sources.indices.contains(index + offset) else { return }
        choose(sources[index + offset])
    }

    public func use(_ folder: URL) {
        guard canChooseSource else { return }
        choose(.other)
        otherFolder = KalicoHome(folder: folder).canBeCopied ? folder : nil
        if otherFolder == nil {
            failure = Failure(moment: .choosing, reason: .noResume)
        }
    }

    public func advance() async {
        guard canAdvance else { return }
        failure = nil
        isWorking = true
        do throws(Failure) {
            step = try await nextStep()
        } catch {
            failure = error
        }
        isWorking = false
    }

    public func goBack() {
        guard canGoBack, let previousStep else { return }
        failure = nil
        step = previousStep
    }

    public func undoSearchChanges() {
        guard case let .search(answers) = step, !isWorking else { return }
        failure = nil
        answers.undoSearchChanges()
    }

    private var previousStep: Step? {
        switch step {
        case .hello, .running: nil
        case .source: .hello
        case .model: .source
        case let .mail(answers): .model(answers)
        case let .search(answers): .mail(answers)
        case let .summary(answers, _): .search(answers)
        }
    }

    private func nextStep() async throws(Failure) -> Step {
        switch step {
        case .hello: return .source
        case .source: return try await bring()
        case let .model(answers): return .mail(answers)
        case let .mail(answers): return .search(answers)
        case let .search(answers):
            try await during(.saving, answers.save)
            return await .summary(answers, answers.check())
        case .summary:
            try await during(.turningOn, turnOn)
            return .running
        case .running: return .running
        }
    }

    private func bring() async throws(Failure) -> Step {
        if let answers {
            return .model(answers)
        }
        guard let folder else {
            isChoosingFolder = true
            return .source
        }
        if !hasData {
            try await during(.copying) { () throws(EngineError) in try await bringData(folder) }
            hasData = true
        }
        let origin = source == .examples ? OnboardingAnswers.Origin.examples : .folder(folder)
        let answers = try await during(.reading) { () throws(EngineError) in
            try await OnboardingAnswers(origin: origin, engine: engine, home: home)
        }
        self.answers = answers
        return .model(answers)
    }

    private var folder: URL? {
        switch source {
        case .found: foundFolder
        case .other: otherFolder
        case .examples: examples
        }
    }

    private func during<Value>(
        _ moment: Failure.Moment, _ work: @MainActor () async throws(EngineError) -> Value,
    ) async throws(Failure) -> Value {
        do throws(EngineError) {
            return try await work()
        } catch {
            throw Failure(moment: moment, reason: error)
        }
    }
}

extension KalicoHome {
    fileprivate var canBeCopied: Bool {
        hasResume || FileManager.default.fileExists(atPath: folder.appending(path: "config/master_cv.example.yaml").path)
    }
}
