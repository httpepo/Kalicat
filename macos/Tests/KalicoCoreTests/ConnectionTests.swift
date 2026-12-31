import Foundation
@testable import KalicoCore
import Testing

private struct FakeServers {
    private static let script = #"""
    #!/bin/sh
    answer=$(cat "$1.json" 2>/dev/null)
    echo "$@" >> calls
    while [ -e "hold-$1" ]; do sleep 0.01; done
    if [ -e "refuse-$1" ]; then echo "Error: $(cat "refuse-$1")" >&2; exit 1; fi
    case "$1 $2" in
    "secret set" | "mail connect") cat > received ;;
    esac
    printf '%s' "$answer"
    """#

    let engine: EngineClient
    private let folder: TemporaryFolder

    init() throws {
        folder = try TemporaryFolder()
        let executable = folder.url.appending(path: "job-engine")
        try write(Self.script, to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        engine = EngineClient(executable: executable, home: folder.url)
    }

    var calls: [String] {
        (try? read("calls"))?.split(separator: "\n").map(String.init) ?? []
    }

    var received: String? {
        try? read("received")
    }

    func listModels(_ models: [String], state: String = "ready") throws {
        let names = models.map { "\"\($0)\"" }.joined(separator: ",")
        try put("models.json", """
        {"schema":1,"state":"\(state)","detail":"","current":"gemma-4-12B-it-oQ4e-mtp",\
        "recommended":"gemma-4-12B-it-oQ4e-mtp","models":[\(names)]}
        """)
    }

    func put(_ file: String, _ text: String) throws {
        try write(text, to: folder.url.appending(path: file))
    }

    func remove(_ file: String) throws {
        try FileManager.default.removeItem(at: folder.url.appending(path: file))
    }

    private func read(_ file: String) throws -> String {
        try String(contentsOf: folder.url.appending(path: file), encoding: .utf8)
    }
}

private func settings(
    model: String = "gemma-4-12B-it-oQ4e-mtp", address: String = "http://127.0.0.1:8000", timeout: Int = 300,
    hasKey: Bool = true, hasMailbox: Bool = true, hasPassword: Bool = true, browser: String = "", found: String = "",
) throws -> EngineSettings {
    try .decode(Data("""
    {"schema":1,"application":{"max_per_day":20,"min_interval_minutes":20,"max_interval_minutes":40,\
    "company_cooldown_days":120,"keep_awake":true},"alerts":{"mac_notification":true,"email":true},\
    "llm":{"base_url":"\(address)","chat_model":"\(model)","timeout_seconds":\(timeout),"reranker_url":"",\
    "has_key":\(hasKey)},"browser":{"chrome_path":"\(browser)","found":"\(found)"},\
    "mail":{"address":"ana@example.org","is_configured":\(hasMailbox),"has_password":\(hasPassword)}}
    """.utf8))
}

@MainActor
struct ModelConnectionTests {
    private let servers: FakeServers
    private let connection: ModelConnection

    init() throws {
        servers = try FakeServers()
        connection = ModelConnection(engine: servers.engine)
    }

    @Test(arguments: [
        ("ready", "gemma-4-12B-it-oQ4e-mtp", true, .ready),
        ("ready", "Qwen3-14B-4bit", true, .ready),
        ("ready", "gemma-3-27b-it-4bit", true, .missing(model: "gemma-3-27b-it-4bit")),
        ("unauthorized", "gemma-4-12B-it-oQ4e-mtp", true, .refused(hasKey: true)),
        ("unauthorized", "gemma-4-12B-it-oQ4e-mtp", false, .refused(hasKey: false)),
        ("unreachable", "gemma-4-12B-it-oQ4e-mtp", true, .silent),
    ] as [(String, String, Bool, ModelHealth)])
    func theHealthIsWhatTheServerSaysAboutTheChosenModel(
        _ state: String, _ chosen: String, _ hasKey: Bool, _ health: ModelHealth,
    ) async throws {
        let models = state == "ready" ? ["Qwen3-14B-4bit", "gemma-4-12B-it-oQ4e-mtp"] : []
        try servers.listModels(models, state: state)
        let settings = try settings(model: chosen, hasKey: hasKey).model
        #expect(ModelHealth(connection, settings) == .checking)

        await connection.check()

        #expect(ModelHealth(connection, settings) == health)
    }

    @Test func aCheckAskedDuringAnotherSeesWhatChanged() async throws {
        try servers.listModels(["old"])
        try servers.put("hold-models", "")
        let first = Task { await connection.check() }
        while servers.calls.isEmpty {
            try await Task.sleep(for: .milliseconds(5))
        }
        let second = Task { await connection.check() }
        await Task.yield()
        #expect(connection.isChecking)

        try servers.listModels(["new"])
        try servers.remove("hold-models")
        await first.value
        await second.value

        #expect(connection.list?.models == ["new"])
        #expect(!connection.isChecking)
    }

    @Test func aKeyGoesInThroughStandardInputAndIsTriedAtOnce() async throws {
        try servers.listModels(["gemma-4-12B-it-oQ4e-mtp"])

        #expect(await connection.store(key: " omlx-key\n"))

        #expect(servers.received == "omlx-key")
        #expect(servers.calls == ["secret set omlx", "models --json"])
        #expect(connection.list?.state == .ready)
    }

    @Test func aKeyThatCannotBeStoredSaysWhy() async throws {
        try servers.put("refuse-secret", "the Keychain is locked")

        #expect(await !connection.store(key: "omlx-key"))

        #expect(connection.error == .failed(exitCode: 1, output: "Error: the Keychain is locked"))
        #expect(try ModelHealth(connection, settings().model)
            == .failed(.failed(exitCode: 1, output: "Error: the Keychain is locked")))
    }

    @Test func theRecommendedModelComesFirstAndSaysHowMuchMemoryItUses() async throws {
        try servers.listModels(["Qwen3-14B-4bit", "gemma-4-12B-it-oQ4e-mtp"])
        await connection.check()

        #expect(ModelChoice.all(in: connection.list, chosen: "Qwen3-14B-4bit") == [
            ModelChoice(name: "gemma-4-12B-it-oQ4e-mtp", detail: "Recomendado. Usa cerca de 8,5 GB de memória."),
            ModelChoice(name: "Qwen3-14B-4bit", detail: "Baixado no oMLX."),
        ])
        #expect(!ModelChoice.note(on: connection.list, chosen: "Qwen3-14B-4bit").contains("recomendado"))
    }

    @Test func theChosenModelIsOnTheListEvenWhenTheServerDoesNotHaveIt() async throws {
        #expect(ModelChoice.all(in: nil, chosen: "gemma").map(\.name) == ["gemma"])

        try servers.listModels(["Qwen3-14B-4bit"])
        await connection.check()

        #expect(ModelChoice.all(in: connection.list, chosen: "gemma") == [
            ModelChoice(name: "gemma", detail: "Não está no oMLX. Baixe de novo ou escolha outro."),
            ModelChoice(name: "Qwen3-14B-4bit", detail: "Baixado no oMLX."),
        ])
        #expect(ModelChoice.note(on: connection.list, chosen: "gemma").hasSuffix(
            "O recomendado é o gemma-4-12B-it-oQ4e-mtp, que usa cerca de 8,5 GB de memória.",
        ))
    }

    @Test(arguments: [
        ("http://127.0.0.1:8000", true), ("https://mac-mini.local/v1", true), ("127.0.0.1:8000", false),
        ("ftp://127.0.0.1", false), ("http://", false), ("", false), ("ana@example.org", false),
    ])
    func onlyAWebAddressCanBeTheServer(_ text: String, _ isAddress: Bool) {
        #expect(EngineSettings.Model.isAddress(text) == isAddress)
    }

    @Test func theAddressIsShownWithoutTheProtocol() throws {
        #expect(try settings().model.place == "127.0.0.1:8000")
        #expect(try settings(address: "https://mac-mini.local/v1").model.place == "mac-mini.local")
        #expect(try settings(address: "mac mini").model.place == "mac mini")
    }

    @Test func theWaitIsInMinutesUnlessTheFileSaysOtherwise() throws {
        #expect(try settings(timeout: 300).model.answerTime == "5 min")
        #expect(try settings(timeout: 90).model.answerTime == "90 s")
    }
}

@MainActor
struct MailConnectionTests {
    private static let account = #"{"schema":1,"address":"ana@example.org","imap_host":"imap.x","smtp_host":"smtp.x"}"#

    private let servers: FakeServers
    private let mail: MailConnection

    init() throws {
        servers = try FakeServers()
        mail = MailConnection(engine: servers.engine)
        try servers.put("mail.json", Self.account)
    }

    @Test func beforeATestOnlyWhatIsStoredIsKnown() throws {
        #expect(try MailHealth(mail.state, settings().mail) == .untested)
        #expect(try MailHealth(mail.state, settings(hasPassword: false).mail) == .withoutPassword)
        #expect(try MailHealth(mail.state, settings(hasMailbox: false, hasPassword: false).mail) == .unset)
    }

    @Test func aLoginGoesInThroughStandardInput() async throws {
        await mail.connect(address: " ana@example.org ", password: "abcd efgh")

        #expect(servers.calls == ["mail connect --json"])
        #expect(servers.received == #"{"address":"ana@example.org","password":"abcd efgh"}"#)
        #expect(try MailHealth(mail.state, settings(hasMailbox: false).mail) == .connected)
    }

    @Test func aLoginThatFailsSaysWhyUntilItIsForgotten() async throws {
        try servers.put("refuse-mail", "IMAP login failed: invalid credentials")
        let error = EngineError.failed(exitCode: 1, output: "Error: IMAP login failed: invalid credentials")

        await mail.check()
        #expect(try MailHealth(mail.state, settings().mail) == .failed(error))

        mail.forgetResult()
        #expect(try MailHealth(mail.state, settings().mail) == .untested)
    }
}

struct AccessTests {
    @Test func theMacAllowsTheBackgroundOnlyWhenItBlocksNoAgent() {
        #expect(BackgroundAccess([.enabled, .enabled]) == .allowed)
        #expect(BackgroundAccess([.enabled, .requiresApproval]) == .blocked)
        #expect(BackgroundAccess([.notRegistered, .notFound]) == .off)
    }

    @Test func aHomeWithoutAgentsHasNothingInTheBackground() throws {
        let folder = try TemporaryFolder()

        #expect(BackgroundAccess.read(in: folder.url) == .off)
    }

    @Test(arguments: [
        ("", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "Google Chrome"),
        ("/Applications/Chromium.app/Contents/MacOS/Chromium", "/Applications/Google Chrome.app/x", "Chromium"),
        ("/opt/homebrew/bin/chromium", "", "chromium"), ("", "", "Google Chrome"),
    ])
    func theBrowserIsCalledByItsName(_ chosen: String, _ found: String, _ name: String) throws {
        #expect(try settings(browser: chosen, found: found).browser.name == name)
    }

    @Test func theKeychainSaysWhichSecretIsMissing() throws {
        #expect(try settings().missingSecrets(modelAsksForKey: true) == nil)
        #expect(try settings(hasKey: false).missingSecrets(modelAsksForKey: true) == "Falta a chave do oMLX")
        #expect(try settings(hasKey: false).missingSecrets(modelAsksForKey: false) == nil)
        #expect(try settings(hasPassword: false).missingSecrets(modelAsksForKey: true) == "Falta a senha do e-mail")
        #expect(try settings(hasKey: false, hasPassword: false).missingSecrets(modelAsksForKey: true)
            == "Faltam a chave e a senha")
        #expect(try settings(hasMailbox: false, hasPassword: false).missingSecrets(modelAsksForKey: true) == nil)
    }

    @Test func aProgramIsWhatTheSetupCheckFound() throws {
        let checks = try SetupCheck.decode(Golden.data("onboard"))
        let states = Program.all.map { ($0.name, $0.label($0.state(in: .success(checks)))) }

        #expect(states.map(\.0) == ["typst", "pdftotext", "pandoc"])
        #expect(states.map(\.1) == ["Instalado", "Falta instalar", "Não instalado"])
        #expect(Program.all.allSatisfy { $0.state(in: nil) == .checking })
        #expect(Program.all.allSatisfy { $0.state(in: .failure(.timedOut(seconds: 60))) == .unknown })
    }
}

struct SettingsTextTests {
    private func detail(_ changes: [String: Any] = [:]) throws -> String {
        let status = try quietStatus(changes)
        let health = Health(status, home: URL(filePath: anaHome))
        return try health.switchDetail(status, applicationsPerDay: 23, phrasing())
    }

    @Test func theCardSaysWhatTheSwitchDoes() throws {
        #expect(Health.running.switchTitle == "O Kalicat está ligado")
        #expect(Health.off.switchTitle == "O Kalicat está desligado")
        #expect(try detail() == "Busca vagas a cada hora e envia até 23 currículos por dia, mesmo com o app fechado.")
        #expect(try detail(["agents": bothOff]) == "Ligue para buscar vagas e enviar currículos.")
        #expect(try detail(["paused_since": "2026-12-13T14:00:00-03:00"])
            == "A busca de vagas continua. Ligue “Enviar currículos” para voltar a enviar.")
    }

    @Test func turningOnSaysHowManyResumesMayGoOut() {
        #expect(Health.turnOnWarning(applicationsPerDay: 1)
            == "Ele vai buscar vagas a cada hora e enviar até 1 currículo por dia, mesmo com o app fechado.")
    }
}
