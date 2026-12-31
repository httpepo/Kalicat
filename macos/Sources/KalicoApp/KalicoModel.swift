import AppKit
import KalicoCore
import Observation
import os

enum Command: Equatable {
    case importFolder(URL)
    case turnOn
    case turnOff
    case pause
    case resume
}

struct CommandFailure {
    let command: Command
    let error: EngineError
}

@MainActor
@Observable
final class KalicoModel {
    private enum Interval {
        static let status = Duration.seconds(10)
        static let setup = Duration.seconds(300)
    }

    private struct SetupRun {
        let config: FileStamp
        let startedAt: ContinuousClock.Instant
    }

    private nonisolated static let log = Logger(subsystem: "com.jobengine.kalico", category: "engine")

    let home: KalicoHome
    let examples: URL
    let updates: UpdateModel
    let version: String
    var screen = Screen.jobs {
        didSet { settingsPage = nil }
    }

    var settingsPage: SettingsPage?
    var isOpening = true
    private(set) var isReady: Bool
    private(set) var isOnboarding: Bool
    private(set) var status: EngineStatus?
    private(set) var statusError: EngineError?
    private(set) var setup: Result<[SetupCheck], EngineError>?
    private(set) var isCheckingSetup = false
    private(set) var running: Command?
    private(set) var failure: CommandFailure?
    private(set) var databaseStamp: FileStamp?

    @ObservationIgnored let engine: EngineClient
    @ObservationIgnored private let statusRefresh = SerialRefresh()
    @ObservationIgnored private let setupRefresh = SerialRefresh()
    @ObservationIgnored private var lastSetupRun: SetupRun?

    init(environment: [String: String] = ProcessInfo.processInfo.environment, bundle: Bundle = .main) {
        home = KalicoHome(environment: environment)
        examples = bundle.resourceURL ?? bundle.bundleURL
        isReady = home.hasResume
        isOnboarding = !home.hasResume
        let executable = environment["KALICO_ENGINE"].map { URL(filePath: $0) }
            ?? bundle.bundleURL.appending(path: "Contents/Helpers/job-engine")
        engine = EngineClient(executable: executable, home: home.folder)
        updates = .ofThisApp(bundle, environment)
        version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "de teste"
        #if DEBUG
        screen = environment["KALICO_SCREEN"].flatMap(Screen.init) ?? screen
        settingsPage = environment["KALICO_SETTINGS"].flatMap(SettingsPage.init)
        isOpening = environment["KALICO_SCREEN"] == nil && settingsPage == nil
        #endif
    }

    var health: Health? {
        status.map { Health($0, home: home.folder) }
    }

    var hasFirstAnswer: Bool {
        status != nil || statusError != nil
    }

    var isUpToDate: Bool {
        status != nil && statusError == nil && setup != nil
    }

    var isShowingFailure: Bool {
        get { failure != nil }
        set {
            if !newValue {
                failure = nil
            }
        }
    }

    @discardableResult
    func perform(_ command: Command) async -> Result<String, EngineError>? {
        guard running == nil else { return nil }
        running = command
        failure = nil
        defer { running = nil }
        do throws(EngineError) {
            let answer = try await run(command)
            if isReady {
                await refreshStatus()
            }
            return .success(answer)
        } catch {
            Self.log.error("\(String(describing: command), privacy: .private): \(error.kind, privacy: .public)")
            failure = CommandFailure(command: command, error: error)
            return .failure(error)
        }
    }

    func finishOnboarding(showing screen: Screen) {
        self.screen = screen
        isOnboarding = false
    }

    func reload() async {
        await refreshStatus()
        await checkSetup()
    }

    private func refreshStatus() async {
        await statusRefresh.run { [self] in
            do throws(EngineError) {
                status = try await engine.status()
                statusError = nil
            } catch {
                Self.log.error("status: \(error.kind, privacy: .public)")
                statusError = error
            }
            databaseStamp = home.databaseStamp
        }
    }

    private func checkSetup() async {
        await setupRefresh.run { [self] in
            isCheckingSetup = true
            lastSetupRun = SetupRun(config: home.configStamp, startedAt: .now)
            do throws(EngineError) {
                setup = try await .success(engine.checkSetup())
            } catch {
                Self.log.error("setup: \(error.kind, privacy: .public)")
                setup = .failure(error)
            }
            isCheckingSetup = false
        }
    }

    func followEngine() async {
        await withDiscardingTaskGroup { group in
            group.addTask { await self.pollStatus() }
            group.addTask { await self.pollSetup() }
            group.addTask { await self.followDatabase() }
            group.addTask { await self.followConfig() }
        }
    }

    private func run(_ command: Command) async throws(EngineError) -> String {
        switch command {
        case let .importFolder(folder): try await bringData(from: folder)
        case .turnOn: try await engine.turnOn()
        case .turnOff: try await engine.turnOff()
        case .pause: try await engine.pause()
        case .resume: try await engine.resume()
        }
    }

    private func bringData(from folder: URL) async throws(EngineError) -> String {
        let answer = try await engine.importFolder(folder)
        if !home.hasResume {
            _ = try await engine.createMissingFiles()
        }
        guard home.hasResume else { throw .noResume }
        isReady = true
        return answer
    }

    private func pollStatus() async {
        while !Task.isCancelled {
            await refreshStatus()
            try? await Task.sleep(for: Interval.status)
        }
    }

    private func pollSetup() async {
        while !Task.isCancelled {
            await checkSetupWhenDue()
            try? await Task.sleep(until: (lastSetupRun?.startedAt ?? .now) + Interval.setup)
        }
    }

    private func followDatabase() async {
        for await _ in home.databaseChanges() {
            await statusRefresh.waitUntilIdle()
            if home.databaseStamp != databaseStamp {
                await refreshStatus()
            }
        }
    }

    private func followConfig() async {
        for await _ in home.configChanges() {
            await refreshStatus()
            await checkSetupWhenDue()
        }
    }

    private func checkSetupWhenDue() async {
        await setupRefresh.waitUntilIdle()
        if let last = lastSetupRun, last.config == home.configStamp, .now - last.startedAt < Interval.setup {
            return
        }
        await checkSetup()
    }
}
