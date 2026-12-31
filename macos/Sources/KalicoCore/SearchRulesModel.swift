import Foundation
import Observation
import os

@MainActor
@Observable
public final class SearchRulesModel {
    public struct Refusal: Equatable, Sendable {
        public let rules: SearchRules
        public let error: EngineError
    }

    private nonisolated static let log = Logger(subsystem: "com.jobengine.kalico", category: "engine")

    public var draft = SearchRules(terms: [], places: [], monthlySalary: [])
    public var newTerm = ""
    public private(set) var error: EngineError?
    public private(set) var refusal: Refusal?
    private var saved: SearchRules?

    @ObservationIgnored private let engine: EngineClient
    @ObservationIgnored private let home: KalicoHome
    @ObservationIgnored private let calm: Duration
    @ObservationIgnored private let work = SerialRefresh()
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var isSaveDue = false

    public init(engine: EngineClient, home: KalicoHome, calm: Duration = .milliseconds(400)) {
        self.engine = engine
        self.home = home
        self.calm = calm
    }

    public var isLoaded: Bool {
        saved != nil
    }

    public var hasChanges: Bool {
        saved.map { $0 != draft } ?? false
    }

    public var hasUnsavedWork: Bool {
        hasChanges || !newTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public func refresh() async {
        await work.run(synchronize)
    }

    public func followFile() async {
        let changes = home.configChanges()
        await refresh()
        for await _ in changes {
            await refresh()
        }
    }

    public func saveSoon() {
        refusal = nil
        waiting?.cancel()
        waiting = Task { [calm] in
            if (try? await Task.sleep(for: calm)) != nil {
                await save()
            }
        }
    }

    public func save() async {
        waiting?.cancel()
        guard hasChanges, draft.gap == nil else {
            refusal = nil
            return
        }
        isSaveDue = true
        await refresh()
    }

    public func leave() async {
        draft.add(newTerm)
        newTerm = ""
        await save()
    }

    public func discardChanges() {
        if let saved {
            draft = saved
        }
    }

    private func synchronize() async {
        if isSaveDue {
            isSaveDue = false
            await write()
        } else {
            await read()
        }
    }

    private func read() async {
        do throws(EngineError) {
            let fresh = try await engine.searchRules()
            adopt(fresh, keepingChanges: hasChanges)
            error = nil
        } catch {
            Self.log.error("rules show: \(error.kind, privacy: .public)")
            self.error = error
        }
    }

    private func write() async {
        guard hasChanges, draft.gap == nil else { return }
        let sent = draft
        do throws(EngineError) {
            let answer = try await engine.save(sent)
            adopt(answer, keepingChanges: draft != sent)
            refusal = nil
        } catch {
            Self.log.error("rules set: \(error.kind, privacy: .public)")
            refusal = Refusal(rules: sent, error: error)
        }
    }

    private func adopt(_ rules: SearchRules, keepingChanges: Bool) {
        saved = rules
        if !keepingChanges {
            draft = rules
        }
    }
}
