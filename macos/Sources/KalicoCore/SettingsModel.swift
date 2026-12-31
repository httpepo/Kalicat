import Foundation
import Observation
import os

@MainActor
@Observable
public final class SettingsModel {
    public struct Refusal: Equatable, Sendable {
        public let change: SettingChange
        public let error: EngineError
    }

    private nonisolated static let log = Logger(subsystem: "com.jobengine.kalico", category: "engine")

    private var pending: [SettingChange] = []
    public private(set) var saved: EngineSettings?
    public private(set) var refusal: Refusal?
    public private(set) var readError: EngineError?

    @ObservationIgnored public var typed: SettingChange?
    @ObservationIgnored private let engine: EngineClient
    @ObservationIgnored private let home: KalicoHome
    @ObservationIgnored private let calm: Duration
    @ObservationIgnored private let work = SerialRefresh()
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var isSendDue = false

    public init(engine: EngineClient, home: KalicoHome, calm: Duration = .milliseconds(400)) {
        self.engine = engine
        self.home = home
        self.calm = calm
    }

    public var settings: EngineSettings? {
        saved.map { pending.reduce(into: $0) { settings, change in change.apply(to: &settings) } }
    }

    public var hasUnsavedWork: Bool {
        !pending.isEmpty || typed != nil
    }

    public func change(_ change: SettingChange) {
        refusal = nil
        if typed?.subject == change.subject {
            typed = nil
        }
        pending.removeAll { $0.subject == change.subject }
        pending.append(change)
        waiting?.cancel()
        waiting = Task { [calm] in
            if (try? await Task.sleep(for: calm)) != nil {
                await finish()
            }
        }
    }

    public func leave() async {
        if let typed {
            change(typed)
        }
        await finish()
    }

    public func finish() async {
        waiting?.cancel()
        guard !pending.isEmpty else { return }
        isSendDue = true
        await refresh()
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

    private func synchronize() async {
        let due = isSendDue ? pending : []
        isSendDue = false
        var isRead = false
        for change in due where pending.contains(change) {
            isRead = await send(change)
        }
        if !isRead {
            await read()
        }
    }

    private func send(_ change: SettingChange) async -> Bool {
        do throws(EngineError) {
            saved = try await engine.change(change)
            readError = nil
            pending.removeAll { $0 == change }
            return true
        } catch {
            Self.log.error("settings set: \(error.kind, privacy: .public)")
            if pending.contains(change) {
                pending.removeAll { $0 == change }
                refusal = Refusal(change: change, error: error)
            }
            return false
        }
    }

    private func read() async {
        do throws(EngineError) {
            saved = try await engine.settings()
            readError = nil
        } catch {
            Self.log.error("settings: \(error.kind, privacy: .public)")
            readError = error
        }
    }
}
