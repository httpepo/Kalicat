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

    @Test func everyBoardCommandHasItsArguments() async throws {
        let client = try client(running: #"echo "$@" > called; echo 7"#)
        func called() throws -> String {
            try EngineProcess.text(Data(contentsOf: home.appending(path: "called")))
        }
        try await client.move(3, to: .interview)
        #expect(try called() == "applications move 3 interview")
        try await client.setNote("Call Ana", of: 3)
        #expect(try called() == "applications note 3")
        try await client.remove(3)
        #expect(try called() == "applications remove 3")
        var application = NewApplication()
        application.company = "Acme"
        application.title = "iOS Engineer"
        #expect(try await client.add(application) == 7)
        #expect(try called() == "applications add --company Acme --title iOS Engineer")
    }

    @Test func aNoteGoesInThroughStandardInput() async throws {
        let client = try client(running: "cat > received; echo 7")
        let received = home.appending(path: "received")
        try await client.setNote("Ligar para a \"Marta\"\nLevar o portfólio", of: 3)
        #expect(try String(contentsOf: received, encoding: .utf8) == "Ligar para a \"Marta\"\nLevar o portfólio")

        var application = NewApplication()
        application.note = "Sent through Ana"
        _ = try await client.add(application)
        #expect(try String(contentsOf: received, encoding: .utf8) == "Sent through Ana")
    }

    @Test func anApplicationWithoutItsNumberIsReported() async throws {
        let client = try client(running: "echo added")

        await #expect(throws: EngineError.badJSON("added")) {
            try await client.add(NewApplication())
        }
    }

    @Test func anEngineThatIgnoresALongInputStillAnswers() async throws {
        let client = try client(running: "exec <&-; sleep 0.2; echo 'Error: database is locked' >&2; exit 1")

        await #expect(throws: EngineError.failed(exitCode: 1, output: "Error: database is locked")) {
            try await client.setNote(String(repeating: "a", count: 2_000_000), of: 3)
        }
    }

    @Test func theReportsAreReadAsJSON() async throws {
        let status = try Golden.data("status")
        let checks = try Golden.data("onboard")
        let board = try Golden.data("applications")
        try status.write(to: home.appending(path: "status.json"))
        try checks.write(to: home.appending(path: "onboard.json"))
        try board.write(to: home.appending(path: "applications.json"))
        let client = try client(running: #"test "$2" = --json && cat "$1.json""#)

        #expect(try await client.status() == .decode(status))
        #expect(try await client.checkSetup() == SetupCheck.decode(checks))
        #expect(try await client.board() == .decode(board))
    }

    @Test func theResumeIsReadAndSentAsJSON() async throws {
        let report = try Golden.data("cv")
        try report.write(to: home.appending(path: "show.json"))
        let client = try client(running: """
        test "$*" = "cv show" && exec cat show.json
        test "$*" = "cv save" && cat > request.json && echo '{"schema": 1, "saved": true, "version": "v2"}'
        """)
        let shown = try await client.readResume()
        let answer = try await client.saveResume(shown.resume, over: shown.version)

        #expect(answer == .saved(version: "v2"))
        let request = try JSONSerialization.jsonObject(
            with: Data(contentsOf: home.appending(path: "request.json")),
        ) as? NSDictionary
        var golden = try JSONSerialization.jsonObject(with: report) as? [String: Any]
        golden?["schema"] = nil
        golden?["problems"] = nil
        #expect(request == golden as NSDictionary?)
    }

    @Test(arguments: [
        (#"{"schema": 1, "saved": false, "reason": "changed", "problems": []}"#, ResumeAnswer.changed),
        (#"{"schema": 1, "saved": false, "reason": "invalid", "problems": ["a"]}"#, .invalid(problems: ["a"])),
    ])
    func aRefusedSaveSaysWhy(_ answer: String, _ meaning: ResumeAnswer) async throws {
        let client = try client(running: "cat > /dev/null; echo '\(answer)'")

        #expect(try await client.saveResume(Resume(), over: "v1") == meaning)
    }

    @Test func aReasonThatTheAppDoesNotKnowIsReported() async throws {
        let client = try client(running: #"echo '{"schema": 1, "saved": false, "reason": "locked", "problems": []}'"#)

        await #expect {
            try await client.saveResume(Resume(), over: "v1")
        } throws: { error in
            if case .badJSON = error as? EngineError { true } else { false }
        }
    }

    @Test func inputLargerThanAPipeArrivesWhole() async throws {
        let client = try client(running: "wc -c")
        let input = Data(repeating: 0x61, count: 3_000_000)

        #expect(try await client.text(["count"], input: input).contains("3000000"))
    }

    @Test func anEngineThatIgnoresItsInputIsNotAProblem() async throws {
        let client = try client(running: "echo 'Error: unknown command' >&2; exit 1")

        await #expect(throws: EngineError.failed(exitCode: 1, output: "Error: unknown command")) {
            try await client.text(["count"], input: Data(repeating: 0x61, count: 3_000_000))
        }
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
