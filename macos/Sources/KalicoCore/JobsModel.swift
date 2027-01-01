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
    private struct Reading {
        let result: Result<JobDetails, EngineError>
        let files: FileStamp
    }

    private struct DetailsRequest: Equatable {
        let job: FoundJob.ID?
        let files: FileStamp?
    }

    private nonisolated static let log = Logger(subsystem: "com.jobengine.kalico", category: "engine")

    public var group = JobGroup.needsYou {
        didSet {
            let wasSearching = isSearching
            search = ""
            if group != oldValue, !wasSearching {
                selection.select(rows.first?.id)
            }
        }
    }

    public var search = "" {
        didSet {
            if search != oldValue {
                results = report?.results(of: search)
                let listed = rows.map(\.id)
                if isSearching {
                    selection.select(listed.first)
                } else {
                    selection.follow(listed, after: listed)
                }
            }
        }
    }

    public private(set) var selection = JobSelection()
    public private(set) var report: JobsReport? {
        didSet { results = report?.results(of: search) }
    }

    public private(set) var reportError: EngineError?
    public private(set) var asking: JobCommand?
    public private(set) var running: JobCommand?
    public private(set) var failure: JobsFailure?
    public private(set) var pace: EngineSettings.Application?
    private var results: [JobsReport.Section]?
    private var stamp: FileStamp?
    private var readings: [FoundJob.ID: Reading] = [:]

    @ObservationIgnored private let engine: EngineClient
    @ObservationIgnored private let home: KalicoHome
    @ObservationIgnored private let pauseBeforeReading: @MainActor () async -> Void
    @ObservationIgnored private let reportRefresh = SerialRefresh()
    @ObservationIgnored private var paceStamp: FileStamp?

    public init(
        engine: EngineClient, home: KalicoHome,
        pauseBeforeReading: @escaping @MainActor () async -> Void = { try? await Task.sleep(for: .milliseconds(120)) },
    ) {
        self.engine = engine
        self.home = home
        self.pauseBeforeReading = pauseBeforeReading
    }

    public var isSearching: Bool {
        results != nil
    }

    public var openGroup: JobGroup? {
        isSearching ? nil : group
    }

    public var rows: [FoundJob] {
        results?.flatMap(\.jobs) ?? report?[group] ?? []
    }

    public var sections: [JobsReport.Section] {
        results ?? report?.sections(of: group) ?? []
    }

    public var cooldownDays: Int {
        report?.cooldownDays ?? 0
    }

    public var needsYouCount: Int {
        report?[.needsYou].count ?? 0
    }

    public var selected: [FoundJob] {
        rows.filter { selection.ids.contains($0.id) }
    }

    public var position: Int? {
        rows.firstIndex { $0.id == selection.cursor }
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

    public func select(_ job: FoundJob.ID) {
        selection.select(job)
    }

    public func toggle(_ job: FoundJob.ID) {
        selection.toggle(job, in: rows.map(\.id))
    }

    public func extendSelection(to job: FoundJob.ID) {
        selection.extend(to: job, in: rows.map(\.id))
    }

    public func selectAll() {
        selection.selectAll(rows.map(\.id))
    }

    public func move(by step: Int, extending: Bool = false) {
        guard let position else { return }
        let target = rows[min(max(position + step, 0), rows.count - 1)].id
        if extending {
            extendSelection(to: target)
        } else {
            select(target)
        }
    }

    public func select(companyStartingWith typed: String) {
        guard let position else { return }
        let start = typed.count > 1 ? position : position + 1
        let match = (rows[start...] + rows[..<start]).first { job in
            job.company.range(of: typed, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
        }
        if let match {
            select(match.id)
        }
    }

    public func jobs(_ ids: Set<FoundJob.ID>) -> [FoundJob] {
        ids.isEmpty ? [] : report?.jobs.filter { ids.contains($0.id) } ?? []
    }

    public func canTake(_ step: JobStep, for jobs: [FoundJob]) -> Bool {
        switch step {
        case .open: !jobs.links.isEmpty
        case let .act(action): running == nil && !jobs.isEmpty && jobs.allSatisfy { $0.actions.contains(action) }
        }
    }

    @discardableResult
    public func choose(_ action: JobAction, for jobs: [FoundJob]) async -> Bool {
        let command = JobCommand(action: action, jobs: jobs)
        guard canTake(.act(action), for: jobs) else { return false }
        guard command.needsConfirmation else { return await perform(command) }
        asking = command
        return false
    }

    @discardableResult
    public func perform(_ command: JobCommand) async -> Bool {
        guard running == nil else { return false }
        running = command
        failure = nil
        defer { running = nil }
        let outcome = await run(command)
        await refresh()
        failure = JobsFailure(command, outcome, Phrasing())
        return failure == nil
    }

    public func refresh() async {
        await reportRefresh.run { [self] in
            stamp = home.jobStamp
            do throws(EngineError) {
                let fresh = try await engine.jobs()
                if fresh != report {
                    let old = rows.map(\.id)
                    report = fresh
                    selection.follow(rows.map(\.id), after: old)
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
        if home.jobStamp != stamp {
            await refresh()
        }
    }

    public var detailsRequest: some Equatable {
        DetailsRequest(job: selection.ids.count == 1 ? selection.ids.first : nil, files: stamp)
    }

    public func details(of job: FoundJob.ID) -> Result<JobDetails, EngineError>? {
        readings[job]?.result
    }

    public func readDetails() async {
        await pauseBeforeReading()
        guard !Task.isCancelled, selection.ids.count == 1, let position else { return }
        let (ids, isQueued) = (rows.map(\.id), rows[position].status == .queued)
        await read(ids[position])
        if isQueued {
            await readPace()
        }
        for neighbor in [position + 1, position - 1] where ids.indices.contains(neighbor) && !Task.isCancelled {
            if readings[ids[neighbor]] == nil {
                await read(ids[neighbor])
            }
        }
    }

    private func readPace() async {
        let config = home.configStamp
        guard paceStamp != config else { return }
        paceStamp = config
        do throws(EngineError) {
            pace = try await engine.settings().application
        } catch {
            Self.log.error("settings: \(error.kind, privacy: .public)")
        }
    }

    private func read(_ job: FoundJob.ID) async {
        let files = home.jobStamp
        let known = readings[job]?.result
        if case .success = known, readings[job]?.files == files {
            return
        }
        if case .failure = known {
            readings[job] = nil
        }
        do throws(EngineError) {
            readings[job] = try await Reading(result: .success(engine.details(of: job)), files: files)
        } catch {
            Self.log.error("details: \(error.kind, privacy: .public)")
            if readings[job] == nil {
                readings[job] = Reading(result: .failure(error), files: files)
            }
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
