import Foundation
import Observation
import os

public struct ModelList: Decodable, Equatable, Sendable {
    public enum State: String, Decodable, Sendable {
        case ready
        case unauthorized
        case unreachable
    }

    public let state: State
    public let detail: String
    public let current: String
    public let recommended: String
    public let models: [String]

    public var hasCurrent: Bool {
        models.contains(current)
    }

    public static func decode(_ data: Data) throws(EngineError) -> ModelList {
        try EngineJSON.decode(ModelList.self, from: data)
    }
}

extension EngineClient {
    public func models() async throws(EngineError) -> ModelList {
        try await .decode(run(["models", "--json"], timeout: timeout))
    }

    public func storeModelKey(_ key: String) async throws(EngineError) {
        _ = try await text(["secret", "set", "omlx"], input: Data(key.utf8))
    }
}

extension EngineError {
    static let keyRefusal = "oMLX refused this key"

    public var isKeyRefusal: Bool {
        if case let .failed(_, output) = self { output.contains(Self.keyRefusal) } else { false }
    }
}

@MainActor
@Observable
public final class ModelConnection {
    private nonisolated static let log = Logger(subsystem: "com.jobengine.kalico", category: "engine")

    public private(set) var list: ModelList?
    public private(set) var error: EngineError?
    public private(set) var isChecking = false

    @ObservationIgnored private let engine: EngineClient
    @ObservationIgnored private let work = SerialRefresh()

    public init(engine: EngineClient) {
        self.engine = engine
    }

    public func check() async {
        await work.run { [self] in
            isChecking = true
            await read()
            isChecking = false
        }
    }

    @discardableResult
    public func store(key: String) async -> Bool {
        guard !isChecking else { return false }
        isChecking = true
        defer { isChecking = false }
        do throws(EngineError) {
            try await engine.storeModelKey(key.trimmingCharacters(in: .whitespacesAndNewlines))
        } catch {
            fail(error)
            return false
        }
        await read()
        return error == nil
    }

    private func read() async {
        do throws(EngineError) {
            list = try await engine.models()
            error = nil
        } catch {
            fail(error)
        }
    }

    private func fail(_ error: EngineError) {
        Self.log.error("models: \(error.kind, privacy: .public)")
        self.error = error
    }
}
