import Foundation
import Observation
import os

public struct MailAccount: Decodable, Equatable, Sendable {
    public let address: String
    public let imapHost: String
    public let smtpHost: String

    public static func decode(_ data: Data) throws(EngineError) -> MailAccount {
        try EngineJSON.decode(MailAccount.self, from: data)
    }
}

extension EngineClient {
    private struct Login: Encodable {
        let address: String
        let password: String
    }

    public func connectMail(address: String, password: String) async throws(EngineError) -> MailAccount {
        let login = try EngineJSON.encode(Login(address: address, password: password))
        return try await .decode(run(["mail", "connect", "--json"], input: login, timeout: timeout))
    }

    public func checkMail() async throws(EngineError) -> MailAccount {
        try await .decode(run(["mail", "check", "--json"], timeout: timeout))
    }
}

@MainActor
@Observable
public final class MailConnection {
    public enum State: Equatable, Sendable {
        case untested
        case testing
        case connected(MailAccount)
        case failed(EngineError)
    }

    private nonisolated static let log = Logger(subsystem: "com.jobengine.kalico", category: "engine")

    public private(set) var state = State.untested

    @ObservationIgnored private let engine: EngineClient

    public init(engine: EngineClient) {
        self.engine = engine
    }

    public var isTesting: Bool {
        state == .testing
    }

    public func check() async {
        await test { engine throws(EngineError) in try await engine.checkMail() }
    }

    public func connect(address: String, password: String) async {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        await test { engine throws(EngineError) in
            try await engine.connectMail(address: address, password: password)
        }
    }

    public func forgetResult() {
        if !isTesting {
            state = .untested
        }
    }

    private func test(_ login: (EngineClient) async throws(EngineError) -> MailAccount) async {
        guard !isTesting else { return }
        state = .testing
        do throws(EngineError) {
            state = try await .connected(login(engine))
        } catch {
            Self.log.error("mail: \(error.kind, privacy: .public)")
            state = .failed(error)
        }
    }
}
