import Foundation
import Observation

@MainActor
@Observable
public final class OnboardingAnswers {
    public typealias Checks = Result<[SetupCheck], EngineError>

    public enum Origin: Equatable, Sendable {
        case folder(URL)
        case examples
    }

    public enum Server: Equatable, Sendable {
        case looking
        case open
        case closed
        case failed(EngineError)
    }

    public enum Key: Equatable, Sendable {
        case stored
        case unneeded
        case missing
        case refused
        case failed(EngineError)
    }

    public enum Model: Equatable, Sendable {
        case looking
        case ready
        case missing
    }

    private struct KeyRefusal {
        let key: String
        let error: EngineError
    }

    private struct Login: Equatable {
        let address: String
        let password: String
    }

    public let origin: Origin
    public let owner: String?
    public let search: SearchRulesModel
    public var key = ""
    public var address: String
    public var password = ""
    public var newTerm = ""
    public var applicationsPerDay: Int
    private let connection: ModelConnection
    private let mail: MailConnection
    private var settings: EngineSettings
    private var hasKey: Bool
    private var keyRefusal: KeyRefusal?
    private var isStoringKey = false
    private var hasLookedForModel = false
    private var knownAddress: String?
    private var tested: Login?

    @ObservationIgnored private let engine: EngineClient

    init(origin: Origin, engine: EngineClient, home: KalicoHome) async throws(EngineError) {
        let settings = try await engine.settings()
        let search = SearchRulesModel(engine: engine, home: home)
        await search.refresh()
        if let error = search.error {
            throw error
        }
        let resume = origin == .examples ? nil : try? await engine.readResume().resume
        self.origin = origin
        self.engine = engine
        self.settings = settings
        self.search = search
        owner = resume?.personal.ownName
        connection = ModelConnection(engine: engine)
        mail = MailConnection(engine: engine)
        applicationsPerDay = settings.application.maxPerDay
        hasKey = settings.model.hasKey
        address = settings.mail.isConfigured ? settings.mail.address : ""
        knownAddress = settings.mail.isConfigured && settings.mail.hasPassword ? settings.mail.address : nil
    }

    public var perDay: Quantity {
        var application = settings.application
        application.maxPerDay = applicationsPerDay
        return application.perDay
    }

    public var serverAddress: String {
        settings.model.place
    }

    public var server: Server {
        if let error = connection.error, keyRefusal == nil {
            return connection.isChecking ? .looking : .failed(error)
        }
        return switch connection.list?.state {
        case .ready, .unauthorized: .open
        case .unreachable: connection.isChecking ? .looking : .closed
        case nil: .looking
        }
    }

    public var keyState: Key {
        if let keyRefusal, keyRefusal.key == key {
            return .failed(keyRefusal.error)
        }
        return switch connection.list?.state {
        case .ready: hasKey ? .stored : .unneeded
        case .unauthorized: hasKey ? .refused : .missing
        case .unreachable, nil: hasKey ? .stored : .missing
        }
    }

    public var needsKey: Bool {
        keyState != .stored && keyState != .unneeded
    }

    public var canStoreKey: Bool {
        !key.isBlank && !isStoringKey
    }

    public func storeKey() async {
        guard canStoreKey else { return }
        isStoringKey = true
        defer { isStoringKey = false }
        let sent = key
        await waitForModel()
        if await connection.store(key: sent) {
            hasKey = true
            keyRefusal = nil
            key = ""
        } else {
            keyRefusal = connection.error.map { KeyRefusal(key: sent, error: $0) }
        }
    }

    public var model: Model {
        if let list = connection.list, list.state == .ready, list.hasCurrent {
            return .ready
        }
        let isUnknown = connection.list == nil && connection.error == nil
        return connection.isChecking || isUnknown ? .looking : .missing
    }

    public var modelName: String {
        connection.list?.current ?? settings.model.chatModel
    }

    public var modelAdvice: String {
        switch (hasLookedForModel, server, keyState) {
        case (false, _, _):
            connection.list.map { $0.current != $0.recommended } == true
                ? "Baixe no oMLX." : "Baixe no oMLX. Usa cerca de 8,5 GB de memória."
        case (true, .closed, _): "Abra o oMLX e verifique de novo."
        case (true, _, .missing), (true, _, .refused): "Guarde a chave e verifique de novo."
        case (true, _, _): "Ainda não apareceu no oMLX. Quando o download terminar, verifique de novo."
        }
    }

    public func checkModel() async {
        await waitForModel()
        keyRefusal = nil
        await connection.check()
    }

    public func lookForModel() async {
        await checkModel()
        hasLookedForModel = true
    }

    private func waitForModel() async {
        for await isChecking in Observations({ [connection] in connection.isChecking }) where !isChecking {
            return
        }
    }

    public var mailState: MailConnection.State {
        tested == Login(address: address, password: password) ? mail.state : .untested
    }

    public var hasKnownPassword: Bool {
        address == knownAddress
    }

    public var canTestMail: Bool {
        !mail.isTesting && address.contains("@") && (!password.isEmpty || hasKnownPassword)
    }

    public func testMail() async {
        guard canTestMail else { return }
        tested = Login(address: address, password: password)
        if password.isEmpty {
            await mail.check()
        } else {
            await mail.connect(address: address, password: password)
        }
        if case let .connected(account) = mail.state {
            knownAddress = account.address
        }
    }

    public func testKnownMail() async {
        if mailState == .untested, password.isEmpty, hasKnownPassword {
            await testMail()
        }
    }

    var hasSearchGap: Bool {
        search.draft.gap(adding: newTerm) != nil
    }

    func undoSearchChanges() {
        search.discardChanges()
        applicationsPerDay = settings.application.maxPerDay
        newTerm = ""
    }

    func save() async throws(EngineError) {
        search.draft.add(newTerm)
        newTerm = ""
        await search.save()
        if let refusal = search.refusal {
            throw refusal.error
        }
        if applicationsPerDay != settings.application.maxPerDay {
            settings = try await engine.change(.applicationsPerDay(applicationsPerDay))
        }
    }

    func check() async -> Checks {
        async let modelCheck: Void = checkModel()
        let checks: Checks
        do throws(EngineError) {
            checks = try await .success(engine.checkSetup())
        } catch {
            checks = .failure(error)
        }
        await modelCheck
        return checks
    }
}

extension Resume.Personal {
    fileprivate var ownName: String? {
        let full = name ?? [firstName, lastName].compactMap(\.self).joined(separator: " ")
        return full.isBlank ? nil : full
    }
}
