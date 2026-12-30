import Foundation
@testable import KalicoCore
import Testing

struct EngineClientTests {
    private let folder: TemporaryFolder
    private let home: URL
    private let engine: URL

    init() throws {
        folder = try TemporaryFolder()
        home = folder.url.appending(path: "Application Support/Kalico", directoryHint: .isDirectory)
        engine = folder.url.appending(path: "job-engine")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    private func client(running script: String, timeout: Duration = .seconds(20)) throws -> EngineClient {
        try write("#!/bin/sh\n\(script)\n", to: engine)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: engine.path)
        return EngineClient(executable: engine, home: home, timeout: timeout)
    }

    @Test func theEngineRunsInTheHomeWithTheHomebrewPath() async throws {
        let client = try client(running: #"pwd -P; echo "$PATH""#)
        let lines = try await client.pause().split(separator: "\n").map(String.init)

        #expect(try lines.first == #require(realpath(home.path, nil).map { String(cString: $0) }))
        #expect(lines.last == "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin")
    }

    @Test func everyCommandHasItsArguments() async throws {
        let client = try client(running: #"echo "$@""#)

        #expect(try await client.turnOn() == "launchd install")
        #expect(try await client.turnOff() == "launchd uninstall")
        #expect(try await client.pause() == "pause")
        #expect(try await client.resume() == "resume")
        #expect(try await client.createMissingFiles() == "onboard")
        #expect(try await client.importFolder(URL(filePath: "/Users/ana/old kalico")) == "import /Users/ana/old kalico")
    }

    @Test func theReportsAreReadAsJSON() async throws {
        let status = try Golden.data("status")
        let checks = try Golden.data("onboard")
        try status.write(to: home.appending(path: "status.json"))
        try checks.write(to: home.appending(path: "onboard.json"))
        let client = try client(running: #"test "$2" = --json && cat "$1.json""#)

        #expect(try await client.status() == .decode(status))
        #expect(try await client.checkSetup() == SetupCheck.decode(checks))
    }

    @Test func importCreatesTheHomeFirst() async throws {
        try FileManager.default.removeItem(at: home)
        let client = try client(running: "pwd")

        #expect(try await client.importFolder(folder.url).hasSuffix("Application Support/Kalico"))
    }

    @Test func aFailureCarriesTheExitCodeAndTheMessage() async throws {
        let client = try client(running: """
        echo 'copying config'
        echo 'Error: data/jobs.db already exists here' >&2
        exit 3
        """)

        await #expect(throws: EngineError.failed(
            exitCode: 3, output: "Error: data/jobs.db already exists here\ncopying config",
        )) {
            try await client.pause()
        }
    }

    @Test func anAnswerThatIsNotJSONIsReported() async throws {
        let client = try client(running: "echo 'not json'")

        await #expect {
            try await client.status()
        } throws: { error in
            if case .badJSON = error as? EngineError { true } else { false }
        }
    }

    @Test func aMissingEngineIsReported() async throws {
        await #expect(throws: EngineError.binaryMissing(path: engine.path)) {
            try await EngineClient(executable: engine, home: home).status()
        }
    }

    @Test func aHungEngineTimesOut() async throws {
        let client = try client(running: "sleep 60; echo late", timeout: .milliseconds(300))
        let started = ContinuousClock.now

        await #expect(throws: EngineError.timedOut(seconds: 0.3)) {
            try await client.status()
        }
        #expect(ContinuousClock.now - started < .seconds(4))
    }

    @Test func anEngineThatIgnoresTheFirstSignalIsKilled() async throws {
        let client = try client(running: "trap '' TERM; sleep 60; echo late", timeout: .milliseconds(300))
        let started = ContinuousClock.now

        await #expect(throws: EngineError.timedOut(seconds: 0.3)) {
            try await client.status()
        }
        #expect(ContinuousClock.now - started < .seconds(30))
    }

    @Test func aCancelledCallerStillGetsTheRealOutcome() async throws {
        let client = try client(running: "sleep 0.5; echo 'Error: database is locked' >&2; exit 1")
        let pause = Task { try await client.pause() }
        try await Task.sleep(for: .milliseconds(150))
        pause.cancel()

        await #expect(throws: EngineError.failed(exitCode: 1, output: "Error: database is locked")) {
            try await pause.value
        }
    }

    @Test func outputLargerThanAPipeDoesNotBlockTheEngine() async throws {
        let client = try client(running: """
        head -c 2000000 /dev/zero | tr '\\0' 'a'
        head -c 2000000 /dev/zero | tr '\\0' 'b' >&2
        """)

        #expect(try await client.pause().count == 2_000_000)
    }
}
