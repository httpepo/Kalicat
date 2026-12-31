import Foundation
@testable import KalicoCore
import Testing

struct HealthTests {
    private let home = URL(filePath: anaHome, directoryHint: .isDirectory)

    private func health(_ agents: [[String: Any]], paused: Bool = false) throws -> Health {
        let pausedSince: Any = paused ? "2026-12-13T14:00:00-03:00" : NSNull()
        return try Health(quietStatus(["agents": agents, "paused_since": pausedSince]), home: home)
    }

    @Test func bothRunningIsRunning() throws {
        #expect(try health(bothRunning) == .running)
    }

    @Test func bothOffIsOff() throws {
        #expect(try health(bothOff) == .off)
        #expect(try health([]) == .off)
    }

    @Test func aPauseShowsOnlyWhileKalicoIsOn() throws {
        #expect(try health(bothRunning, paused: true) == .paused)
        #expect(try health(bothOff, paused: true) == .off)
    }

    @Test func aRestartComesBeforeAPause() throws {
        #expect(try health([agent("collect", "restarting"), agent("apply", "running")], paused: true) == .restarting)
    }

    @Test func aFailureComesBeforeARestart() throws {
        let health = try health([agent("collect", "restarting"), agent("apply", "failed", error: "Error: no template")])

        #expect(health == .failed(stopped: [
            .init(name: .apply, state: .failed, home: anaHome, otherProgram: nil, error: "Error: no template"),
        ]))
        #expect(health.title == "Os envios pararam")
        #expect(health.engineMessage == "Error: no template")
    }

    @Test func oneOffWhileTheOtherIsOnIsAFailure() throws {
        let health = try health([agent("collect", "off", home: nil), agent("apply", "running")], paused: true)

        #expect(health == .failed(stopped: [
            .init(name: .collect, state: .off, home: nil, otherProgram: nil, error: nil),
        ]))
        #expect(health.title == "A busca de vagas parou")
        #expect(health.engineMessage == nil)
    }

    @Test func bothFailedSaysThatKalicoStopped() throws {
        let health = try health([
            agent("collect", "failed", error: "Error: engine.yaml: bad port"), agent("apply", "failed", error: ""),
        ])

        #expect(health.title == "O Kalicat parou")
        #expect(health.engineMessage == "Error: engine.yaml: bad port")
    }

    @Test func anotherFolderComesBeforeEverything() throws {
        let other = "/Users/ana/Developer/kalico"

        #expect(try health([agent("collect", "failed", home: other), agent("apply", "off", home: nil)])
            == .elsewhere(home: URL(filePath: other, directoryHint: .isDirectory)))
        #expect(try health([agent("collect", "running"), agent("apply", "running", home: other)], paused: true)
            == .elsewhere(home: URL(filePath: other, directoryHint: .isDirectory)))
    }

    @Test(arguments: ["running", "restarting"])
    func theAppFromBeforeTheNewNameIsToldApart(_ state: String) throws {
        let agents = [
            agent("collect", state, otherProgram: formerEngine), agent("apply", state, otherProgram: formerEngine),
        ]
        let status = try quietStatus(["agents": agents])
        let health = Health(status, home: home)

        #expect(health == .inAnotherApp(URL(filePath: "/Applications/Kalico.app", directoryHint: .isDirectory)))
        #expect(health.isOn)
        #expect(health.canPause)
        #expect(health.engineMessage == nil)
        #expect(try health.summary(status, phrasing())
            == "Quem busca e envia é /Applications/Kalico.app. Desligue e ligue de novo para este app assumir.")
    }

    @Test func aFailureOfTheAppFromBeforeAsksToTurnOffAndOn() throws {
        let error = "Error: profile_rules.yaml: field disabled not found"
        let status = try quietStatus(["agents": [
            agent("collect", "failed", otherProgram: formerEngine, error: error),
            agent("apply", "running", otherProgram: formerEngine),
        ]])
        let health = Health(status, home: home)

        #expect(health.title == "A busca de vagas parou")
        #expect(health.engineMessage == error)
        #expect(try health.summary(status, phrasing()) == "Desligue e ligue o Kalicat de novo.")
    }

    @Test func anEngineOutsideAnAppIsNamedByItsPath() throws {
        let program = "/Users/ana/kalico/bin/job-engine"

        #expect(try health([agent("collect", "running", otherProgram: program), agent("apply", "off", home: nil)])
            == .inAnotherApp(URL(filePath: program, directoryHint: .notDirectory)))
    }

    @Test func aLinkToTheSameFolderIsTheSameFolder() throws {
        let temporary = try TemporaryFolder()
        let folder = temporary.url.appending(path: "Kalico", directoryHint: .isDirectory)
        let link = temporary.url.appending(path: "link", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: folder)
        let status = try quietStatus(["agents": [
            agent("collect", "running", home: link.path), agent("apply", "running", home: folder.path),
        ]])

        #expect(Health(status, home: folder) == .running)
        #expect(Health(status, home: link) == .running)
    }

    @Test(arguments: [
        ("running", "running", true), ("running", "restarting", true), ("failed", "running", true),
        ("running", "failed", false), ("failed", "failed", false), ("off", "off", false),
    ])
    func applicationsCanBePausedOnlyWhileTheyAreSent(_ collect: String, _ apply: String, _ canPause: Bool) throws {
        #expect(try health([agent("collect", collect), agent("apply", apply)]).canPause == canPause)
    }

    @Test(arguments: ["off", "running", "restarting", "failed"])
    func onlyOffIsOff(_ state: String) throws {
        let health = try health([agent("collect", state), agent("apply", state)])

        #expect(health.isOn == (state != "off"))
    }

    @Test(arguments: [
        ("off", "off", "Nada é enviado"), ("failed", "running", "A busca parou"),
        ("running", "failed", "Os envios pararam"), ("failed", "failed", "Tudo parou"),
        ("restarting", "running", "Volta em minutos"), ("running", "running", "7 de 20 envios hoje"),
    ])
    func theSidebarSaysInFewWordsWhatIsGoingOn(_ collect: String, _ apply: String, _ caption: String) throws {
        let quota: [String: Any] = ["day": "2026-12-13", "submitted": 7, "max_per_day": 20]
        let status = try quietStatus(["agents": [agent("collect", collect), agent("apply", apply)], "quota": quota])

        #expect(Health(status, home: home).caption(status) == caption)
    }

    @Test func anotherFolderUsesOtherData() throws {
        let status = try quietStatus(["agents": [agent("collect", "running", home: "/Users/ana/Developer/kalico")]])

        #expect(Health(status, home: home).caption(status) == "Usa outros dados")
    }

    @Test func aSearchIsInProgressUntilItsCycleFinishes() throws {
        let start = "2026-12-13T14:50:00-03:00"
        let running: [String: Any] = ["started_at": start, "error": ""]
        let finished = running.merging(["finished_at": "2026-12-13T14:52:00-03:00"]) { _, new in new }

        #expect(try quietStatus(["cycle": running]).isSearching)
        #expect(try !quietStatus(["cycle": finished]).isSearching)
        #expect(try !quietStatus().isSearching)
    }
}

struct HealthSummaryTests {
    private let home = URL(filePath: anaHome, directoryHint: .isDirectory)

    private func summary(_ changes: [String: Any]) throws -> String {
        let status = try quietStatus(changes)
        return try Health(status, home: home).summary(status, phrasing())
    }

    @Test func runningTellsTheLastSearchAndTheNextApplication() throws {
        let summary = try summary([
            "cycle": [
                "started_at": "2026-12-13T14:40:00-03:00", "finished_at": "2026-12-13T14:48:00-03:00",
                "next_at": "2026-12-13T15:40:00-03:00", "error": "",
            ],
            "next_application_at": "2026-12-13T15:20:00-03:00",
        ])

        #expect(summary == "Última busca há 12 min. Próximo envio por volta de 15:20.")
    }

    @Test func runningTellsASearchInProgressAndTheApplicationOfTomorrow() throws {
        let summary = try summary([
            "cycle": ["started_at": "2026-12-13T14:58:00-03:00"],
            "next_application_at": "2026-12-14T00:05:00-03:00",
        ])

        #expect(summary == "Buscando vagas agora. Próximo envio amanhã, por volta de 00:05.")
    }

    @Test func runningTellsWhyThereIsNoNextApplication() throws {
        let full = ["day": "2026-12-13", "submitted": 20, "max_per_day": 20] as [String: Any]

        #expect(try summary([:]) == "A primeira busca ainda não começou. Nenhuma vaga para enviar agora.")
        #expect(try summary(["queue": [job("Acme")]])
            == "A primeira busca ainda não começou. 1 vaga na fila de envio.")
        #expect(try summary(["queue": [job("Acme"), job("Beta")], "quota": full])
            == "A primeira busca ainda não começou. O limite de envios de hoje foi atingido.")
    }

    @Test func pausedTellsWhatStopsAndSinceWhen() throws {
        let status = try quietStatus(["paused_since": "2026-12-13T13:00:00-03:00"])

        #expect(try Health(status, home: home).summary(status, phrasing())
            == "A busca de vagas continua. Nada é enviado até você retomar.")
        #expect(try status.pauseText(phrasing()) == "Pausados há 2 h")
        #expect(try quietStatus().pauseText(phrasing()).isEmpty)
    }

    @Test func offTellsWhatTurningOnDoes() throws {
        #expect(try summary(["agents": bothOff]) == "Ligue para buscar vagas e enviar currículos.")
    }

    @Test func aCrashComesBackAloneAndAHalfInstallDoesNot() throws {
        let crashed = [agent("collect", "running"), agent("apply", "failed", error: "Error: x")]
        let halfInstalled = [agent("collect", "failed", error: "Error: x"), agent("apply", "off", home: nil)]

        #expect(try summary(["agents": crashed]) == "O Kalicat tenta de novo sozinho em alguns minutos.")
        #expect(try summary(["agents": halfInstalled]) == "Desligue e ligue o Kalicat de novo.")
    }

    @Test func anotherFolderIsNamed() throws {
        let other = NSHomeDirectory() + "/Developer/kalico"
        let agents = [agent("collect", "running", home: other), agent("apply", "running", home: other)]

        #expect(try summary(["agents": agents])
            == "Ele usa os dados de ~/Developer/kalico. Desligue e ligue de novo para usar os dados deste app.")
    }

    @Test func theQuotaAgreesInNumber() throws {
        let one = ["day": "2026-12-13", "submitted": 0, "max_per_day": 1] as [String: Any]

        #expect(try Golden.status().quotaText == "1 de 20 envios hoje")
        #expect(try Golden.status().quotaLimitText == "de 20 envios hoje")
        #expect(try quietStatus(["quota": one]).quotaText == "0 de 1 envio hoje")
    }
}
