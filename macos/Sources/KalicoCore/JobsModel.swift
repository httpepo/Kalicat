import Foundation
import Observation
import os

public struct JobCommand: Equatable, Sendable {
    public let action: JobAction
    public let jobs: [FoundJob]

    public init(action: JobAction, jobs: [FoundJob]) {
        self.action = action
        self.jobs = jobs
    }

    var needsConfirmation: Bool {
        action == .markApplied || jobs.contains(where: \.afterSubmit)
    }
}

@MainActor
@Observable
public final class JobsModel {
    private nonisolated static let log = Logger(subsystem: "com.jobengine.kalico", category: "engine")

    public var group = JobGroup.needsYou {
        didSet {
            if group != oldValue {
                selection = []
            }
        }
    }

    public var selection: Set<FoundJob.ID> = []
    public private(set) var report: JobsReport?
    public private(set) var reportError: EngineError?
    public private(set) var asking: JobCommand?
    public private(set) var running: JobCommand?
    public private(set) var failure: JobsFailure?

    @ObservationIgnored private let engine: EngineClient
    @ObservationIgnored private let home: KalicoHome
    @ObservationIgnored private let reportRefresh = SerialRefresh()
    @ObservationIgnored private var databaseStamp: FileStamp?

    public init(engine: EngineClient, home: KalicoHome) {
        self.engine = engine
        self.home = home
    }

    public var rows: [FoundJob] {
        report?[group] ?? []
    }

    public var needsYouCount: Int {
        report?[.needsYou].count ?? 0
    }

    public var isAsking: Bool {
        get { asking != nil }
        set {
            if !newValue {
                asking = nil
            }
        }
    }

    public var isShowingFailure: Bool {
        get { failure != nil }
        set {
            if !newValue {
                failure = nil
            }
        }
    }

    public func jobs(_ ids: Set<FoundJob.ID>) -> [FoundJob] {
        ids.isEmpty ? [] : report?.jobs.filter { ids.contains($0.id) } ?? []
    }

    public func canPerform(_ action: JobAction, on jobs: [FoundJob]) -> Bool {
        running == nil && !jobs.isEmpty && jobs.allSatisfy { $0.actions.contains(action) }
    }

    public func choose(_ action: JobAction, for jobs: [FoundJob]) async {
        let command = JobCommand(action: action, jobs: jobs)
        if command.needsConfirmation {
            asking = command
        } else {
            await perform(command)
        }
    }

    @discardableResult
    public func perform(_ command: JobCommand) async -> Result<[JobResult], EngineError>? {
        guard running == nil else { return nil }
        running = command
        failure = nil
        defer { running = nil }
        let outcome = await run(command)
        await refresh()
        failure = JobsFailure(command, outcome)
        return outcome
    }

    public func refresh() async {
        await reportRefresh.run { [self] in
            databaseStamp = home.databaseStamp
            do throws(EngineError) {
                let fresh = try await engine.jobs()
                if fresh != report {
                    report = fresh
                    selection.formIntersection(rows.map(\.id))
                }
                reportError = nil
            } catch {
                Self.log.error("jobs: \(error.kind, privacy: .public)")
                reportError = error
            }
        }
    }

    public func refreshIfChanged() async {
        await reportRefresh.waitUntilIdle()
        if home.databaseStamp != databaseStamp {
            await refresh()
        }
    }

    private func run(_ command: JobCommand) async -> Result<[JobResult], EngineError> {
        let ids = command.jobs.map(\.id)
        do throws(EngineError) {
            return switch command.action {
            case .requeue: try await .success(engine.requeue(ids))
            case .markApplied: try await .success(engine.markApplied(ids))
            }
        } catch {
            Self.log.error("\(command.action.rawValue, privacy: .public): \(error.kind, privacy: .public)")
            return .failure(error)
        }
    }
}
