import Foundation

public struct EngineClient: Sendable {
    private let executable: URL
    private let home: URL
    private let timeout: Duration
    private let importTimeout: Duration

    public init(
        executable: URL,
        home: URL,
        timeout: Duration = .seconds(60),
        importTimeout: Duration = .seconds(1800),
    ) {
        self.executable = executable
        self.home = home
        self.timeout = timeout
        self.importTimeout = importTimeout
    }

    public func status() async throws(EngineError) -> EngineStatus {
        try await .decode(run(["status", "--json"], timeout: timeout))
    }

    public func checkSetup() async throws(EngineError) -> [SetupCheck] {
        try await SetupCheck.decode(run(["onboard", "--json"], timeout: timeout))
    }

    public func importFolder(_ folder: URL) async throws(EngineError) -> String {
        do {
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        } catch {
            throw .launchFailed(error.localizedDescription)
        }
        return try await EngineProcess.text(run(["import", folder.path], timeout: importTimeout))
    }

    public func createMissingFiles() async throws(EngineError) -> String {
        try await text(["onboard"])
    }

    public func turnOn() async throws(EngineError) -> String {
        try await text(["launchd", "install"])
    }

    public func turnOff() async throws(EngineError) -> String {
        try await text(["launchd", "uninstall"])
    }

    public func pause() async throws(EngineError) -> String {
        try await text(["pause"])
    }

    public func resume() async throws(EngineError) -> String {
        try await text(["resume"])
    }

    private func text(_ arguments: [String]) async throws(EngineError) -> String {
        try await EngineProcess.text(run(arguments, timeout: timeout))
    }

    private func run(_ arguments: [String], timeout: Duration) async throws(EngineError) -> Data {
        try await EngineProcess(executable: executable, home: home, arguments: arguments, timeout: timeout).run()
    }
}
