import Foundation
@testable import KalicoCore
import Testing

@MainActor
struct OnboardingAnswersTests {
    private let fake: FakeSetup
    private let project = URL(filePath: "/Users/ana/Projetos/kalicat", directoryHint: .isDirectory)

    init() throws {
        fake = try FakeSetup()
    }

    private func answers(from origin: OnboardingAnswers.Origin? = nil) async throws -> OnboardingAnswers {
        try await OnboardingAnswers(origin: origin ?? .folder(project), engine: fake.engine, home: fake.home)
    }

    private func rows(_ answers: OnboardingAnswers, _ checks: OnboardingAnswers.Checks) -> [String: String] {
        Dictionary(uniqueKeysWithValues: answers.summary(checks).rows.map { ($0.name, $0.text) })
    }

    @Test func theAnswersStartWithWhatTheDataSays() async throws {
        let answers = try await answers()

        #expect(answers.owner == "Ana Souza")
        #expect(answers.serverAddress == "127.0.0.1:8000")
        #expect(answers.address == "ana@vagas.dev")
        #expect(answers.applicationsPerDay == 20)
        #expect(answers.search.draft.terms == ["Swift", "iOS"])
    }

    @Test func theAddressOfTheExamplesIsNotShown() async throws {
        try fake.settings(address: "engine@example.com", hasPassword: false)

        #expect(try await answers(from: .examples).address.isEmpty)
    }

    @Test(arguments: [
        (ModelList.State.ready, true, OnboardingAnswers.Server.open, OnboardingAnswers.Key.stored),
        (.ready, false, .open, .unneeded),
        (.unauthorized, false, .open, .missing),
        (.unauthorized, true, .open, .refused),
        (.unreachable, true, .closed, .stored),
        (.unreachable, false, .closed, .missing),
    ])
    func eachAnswerOfOMLXHasItsState(
        _ state: ModelList.State, _ hasKey: Bool, _ server: OnboardingAnswers.Server, _ key: OnboardingAnswers.Key,
    ) async throws {
        try fake.settings(hasKey: hasKey)
        try fake.models(state)
        let answers = try await answers()
        #expect(answers.server == .looking)
        #expect(answers.model == .looking)
        await answers.checkModel()

        #expect(answers.server == server)
        #expect(answers.keyState == key)
        #expect(answers.model == (state == .ready ? .ready : .missing))
    }

    @Test func aStoredKeyOpensOMLX() async throws {
        try fake.settings(hasKey: false)
        try fake.models(.unauthorized)
        try fake.models(.ready, in: "models-with-key.json")
        let answers = try await answers()
        await answers.checkModel()
        #expect(!answers.canStoreKey)

        answers.key = " omlx-key\n"
        await answers.storeKey()

        #expect(try fake.text("secret") == "omlx-key")
        #expect(answers.keyState == .stored)
        #expect(answers.model == .ready)
        #expect(answers.key.isEmpty)
    }

    @Test func aKeyThatWasNotStoredStaysInTheField() async throws {
        try fake.settings(hasKey: false)
        try fake.models(.unauthorized)
        try fake.refuse("secret-set", "the Keychain refused the key")
        let answers = try await answers()
        await answers.checkModel()
        answers.key = "omlx-key"
        await answers.storeKey()

        let refusal = EngineError.failed(exitCode: 1, output: "Error: the Keychain refused the key")
        #expect(answers.keyState == .failed(refusal))
        #expect(answers.server == .open)
        #expect(answers.key == "omlx-key")

        answers.key = "omlx-key-2"
        #expect(answers.keyState == .missing)
        #expect(answers.server == .open)
    }

    @Test func aKeyThatOMLXRefusesStaysInTheFieldAndSaysSo() async throws {
        try fake.settings(hasKey: true)
        try fake.models(.ready)
        try fake.refuse("secret-set", "\(EngineError.keyRefusal): API key required")
        let answers = try await answers()
        await answers.checkModel()
        answers.key = "omlx-key"
        await answers.storeKey()

        #expect(answers.keyState == .refused)
        #expect(answers.key == "omlx-key")
        answers.key = ""
        #expect(answers.keyState == .stored)

        let engine = Golden.repository.appending(path: "internal/cli/secret.go")
        #expect(try String(contentsOf: engine, encoding: .utf8).contains("\"\(EngineError.keyRefusal): %s\""))
    }

    @Test func aKeyStoredDuringACheckIsNotLost() async throws {
        try fake.settings(hasKey: false)
        try fake.models(.unauthorized)
        try fake.models(.ready, in: "models-with-key.json")
        try write("", to: fake.file("hold-models"))
        let answers = try await answers()
        let check = Task { await answers.checkModel() }
        while !fake.calls.contains("models --json") {
            try await Task.sleep(for: .milliseconds(5))
        }
        answers.key = "omlx-key"
        #expect(answers.canStoreKey)
        let store = Task { await answers.storeKey() }
        await Task.yield()
        #expect(!answers.canStoreKey)
        try FileManager.default.removeItem(at: fake.file("hold-models"))
        await check.value
        await store.value

        #expect(try fake.text("secret") == "omlx-key")
        #expect(answers.model == .ready)
    }

    @Test func aModelIsMissingUntilItIsDownloaded() async throws {
        try fake.models(.ready, downloaded: ["Qwen3-14B-4bit"])
        let answers = try await answers()
        await answers.checkModel()
        #expect(answers.model == .missing)
        #expect(answers.modelName == "gemma-4-12B-it-oQ4e-mtp")

        try fake.models(.ready)
        await answers.checkModel()
        #expect(answers.model == .ready)
    }

    @Test(arguments: [
        (ModelList.State.ready, "Ainda não apareceu no oMLX. Quando o download terminar, verifique de novo."),
        (.unreachable, "Abra o oMLX e verifique de novo."),
        (.unauthorized, "Guarde a chave e verifique de novo."),
    ])
    func lookingForTheModelSaysWhatIsInTheWay(state: ModelList.State, advice: String) async throws {
        try fake.settings(hasKey: false)
        try fake.models(state, downloaded: [])
        let answers = try await answers()
        await answers.checkModel()
        #expect(answers.modelAdvice == "Baixe no oMLX. Usa cerca de 8,5 GB de memória.")

        await answers.lookForModel()
        #expect(answers.model == .missing)
        #expect(answers.modelAdvice == advice)
    }

    @Test func theDailyLimitStopsWhereTheSettingsDo() async throws {
        let answers = try await answers()
        answers.applicationsPerDay = 40
        #expect(answers.perDay.lower == 39)
        #expect(answers.perDay.higher == nil)
    }

    @Test func anEngineThatDoesNotAnswerIsNotAClosedOMLX() async throws {
        try fake.refuse("models---json", "engine.yaml: line 3")
        let answers = try await answers()
        await answers.checkModel()

        #expect(answers.server == .failed(.failed(exitCode: 1, output: "Error: engine.yaml: line 3")))
        #expect(answers.model == .missing)
    }

    @Test func aKnownPasswordIsTestedWithoutTypingItAgain() async throws {
        let answers = try await answers()
        #expect(answers.hasKnownPassword)
        await answers.testKnownMail()

        #expect(fake.calls.last == "mail check --json")
        #expect(answers.mailState == .connected(MailAccount(address: "ana@vagas.dev", imapHost: "", smtpHost: "")))

        answers.address = "outra@vagas.dev"
        #expect(answers.mailState == .untested)
        #expect(!answers.canTestMail)
        await answers.testKnownMail()
        #expect(fake.calls.last == "mail check --json")
        #expect(answers.mailState == .untested)
    }

    @Test func aTypedPasswordGoesInThroughStandardInput() async throws {
        try fake.settings(address: "engine@example.com", hasPassword: false)
        let answers = try await answers()
        for (address, password, canTest) in [
            ("", "", false), ("ana@vagas.dev", "", false), ("ana", "app password", false),
            ("ana@vagas.dev", "app password", true),
        ] {
            answers.address = address
            answers.password = password
            #expect(answers.canTestMail == canTest)
        }
        await answers.testMail()

        #expect(fake.calls.last == "mail connect --json")
        #expect(try fake.text("login.json") == #"{"address":"ana@vagas.dev","password":"app password"}"#)
        #expect(answers.hasKnownPassword)
    }

    @Test func aResultIsOnlyOfTheLoginThatWasTested() async throws {
        try write("", to: fake.file("hold-mail"))
        let answers = try await answers()
        let test = Task { await answers.testKnownMail() }
        while !fake.calls.contains("mail check --json") {
            try await Task.sleep(for: .milliseconds(5))
        }
        #expect(answers.mailState == .testing)
        answers.address = "outra@vagas.dev"
        try FileManager.default.removeItem(at: fake.file("hold-mail"))
        await test.value
        #expect(answers.mailState == .untested)

        answers.address = "ana@vagas.dev"
        #expect(answers.mailState == .connected(MailAccount(address: "ana@vagas.dev", imapHost: "", smtpHost: "")))
    }

    @Test func theSummarySaysWhatWasChosen() async throws {
        let answers = try await answers()
        await answers.checkModel()
        await answers.testMail()
        answers.applicationsPerDay = 21
        let summary = answers.summary(.success([]))

        #expect(summary.canTurnOn)
        #expect(summary.promise == "Ele vai buscar vagas a cada hora e enviar até 21 currículos por dia, "
            + "mesmo com o app fechado.")
        #expect(summary.rows.map(\.name) == ["Currículo", "IA", "E-mail", "Vagas"])
        #expect(summary.rows.map(\.text) == [
            "Ana Souza, copiado de /Users/ana/Projetos/kalicat", "gemma-4-12B, no oMLX", "ana@vagas.dev",
            "Swift, iOS. Remoto no Brasil",
        ])
        #expect(summary.rows.allSatisfy { $0.advice == nil })

        answers.search.draft.places[1].isOn = true
        #expect(rows(answers, .success([]))["Vagas"] == "Swift, iOS. 2 lugares")
    }

    @Test func aResumeThatDoesNotOpenIsStillInTheSummary() async throws {
        try fake.refuse("cv-show", "master_cv.yaml: line 3")
        try fake.problems(.masterCV)
        let answers = try await answers()
        let summary = await answers.summary(answers.check())

        #expect(summary.rows[0].text == "Copiado de /Users/ana/Projetos/kalicat")
        #expect(summary.needsResume)
        #expect(!summary.canTurnOn)
    }

    @Test func theExamplesStillHaveToBeFilledIn() async throws {
        try fake.problems(.masterCV, .qaMemory, .visa, .mailbox)
        let answers = try await answers(from: .examples)
        let summary = await answers.summary(answers.check())

        #expect(!summary.canTurnOn)
        #expect(summary.needsResume)
        #expect(summary.rows.map(\.name) == ["Currículo", "Respostas", "IA", "E-mail", "Vagas"])
        #expect(summary.rows.prefix(2).map(\.text) == [
            "Com os exemplos, para preencher", "Com os exemplos, para preencher",
        ])
    }

    @Test(arguments: [
        (ModelList.State.unreachable, true, "Falta abrir o oMLX"), (.unauthorized, false, "Falta a chave do oMLX"),
        (.unauthorized, true, "O oMLX recusou a chave"), (.ready, true, "Falta o modelo"),
    ])
    func kalicatNeedsTheModel(_ state: ModelList.State, _ hasKey: Bool, _ text: String) async throws {
        try fake.settings(hasKey: hasKey)
        try fake.models(state, downloaded: [])
        let answers = try await answers()
        let checks = await answers.check()

        #expect(rows(answers, checks)["IA"] == text)
        #expect(!answers.summary(checks).canTurnOn)
    }

    @Test func kalicatTurnsOnWithoutTheMailbox() async throws {
        let answers = try await answers()
        await answers.checkModel()
        #expect(rows(answers, .success([]))["E-mail"] == "Falta testar a senha")

        try fake.refuse("mail-check", "IMAP login failed: Invalid credentials")
        await answers.testMail()
        #expect(rows(answers, .success([]))["E-mail"] == "Não entrou na caixa de entrada")
        answers.address = ""
        #expect(rows(answers, .success([]))["E-mail"] == "Falta o endereço")
        #expect(answers.summary(.success([])).canTurnOn)
    }

    @Test(arguments: [
        ([SetupCheck.Subject.typst], "Falta o typst", "brew install typst"),
        ([.pdftotext], "Falta o pdftotext", "brew install poppler"),
        ([.typst, .pdftotext], "Faltam o typst e o pdftotext", "brew install typst poppler"),
    ])
    func aMissingProgramStopsKalicat(
        _ missing: [SetupCheck.Subject], _ text: String, _ command: String,
    ) async throws {
        let answers = try await answers()
        await answers.checkModel()
        let checks = missing.map { SetupCheck(subject: $0, state: .problem, detail: "") }
        let summary = answers.summary(.success(checks))

        #expect(summary.rows.last?.text == text)
        #expect(summary.rows.last?.advice?.contains(command) == true)
        #expect(!summary.canTurnOn)
        #expect(!summary.needsResume)
    }

    @Test func aCheckThatFailsStopsKalicat() async throws {
        let answers = try await answers()
        await answers.checkModel()
        let summary = answers.summary(.failure(.timedOut(seconds: 60)))

        #expect(summary.rows.last?.text == "Não foi possível verificar")
        #expect(summary.rows.last?.advice == "O Kalicat demorou demais para responder. Tente de novo.")
        #expect(!summary.canTurnOn)
    }
}
