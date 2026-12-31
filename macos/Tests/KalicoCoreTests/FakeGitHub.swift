import Foundation
@testable import KalicoCore
import Network
import Synchronization

final class FakeGitHub: Sendable {
    enum Answer {
        case reply(Int, Data)
        case cut(Data)
        case stalled(Data)
    }

    static let latest = "/repos/httpepo/Kalicat/releases/latest"

    private let listener: NWListener
    private let answers = Mutex<[String: Answer]>([:])
    private let received = Mutex<[String]>([])
    private let open = Mutex<[NWConnection]>([])

    init() async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in self?.serve(connection) }
        let (states, state) = AsyncStream.makeStream(of: NWListener.State.self)
        listener.stateUpdateHandler = { state.yield($0) }
        listener.start(queue: .global())
        for await case .ready in states {
            break
        }
    }

    deinit {
        stop()
    }

    var requests: [String] {
        received.withLock(\.self)
    }

    var releases: Releases {
        let address = "http://127.0.0.1:\(listener.port?.rawValue ?? 0)"
        return Releases(api: address, site: address)
    }

    func answer(_ path: String, _ answer: Answer) {
        answers.withLock { $0[path] = answer }
    }

    func publish(_ version: String, _ image: Answer? = nil) throws {
        let name = "Kalicat-\(version).dmg"
        let release = ["tag_name": "v\(version)", "assets": [["name": name]]] as [String: Any]
        try answer(Self.latest, .reply(200, JSONSerialization.data(withJSONObject: release)))
        if let image {
            answer("/httpepo/Kalicat/releases/download/v\(version)/\(name)", image)
        }
    }

    func stop() {
        listener.cancel()
        open.withLock { $0 }.forEach { $0.cancel() }
    }

    private func serve(_ connection: NWConnection) {
        open.withLock { $0.append(connection) }
        connection.start(queue: .global())
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [self] data, _, _, _ in
            let request = String(decoding: data ?? Data(), as: UTF8.self).split(separator: " ")
            guard request.count > 1 else { return }
            let path = String(request[1])
            received.withLock { $0.append(path) }
            switch answers.withLock({ $0[path] }) ?? .reply(404, Data("{}".utf8)) {
            case let .reply(status, body): send(status, body, of: body.count, on: connection, thenClose: true)
            case let .cut(body): send(200, body.prefix(body.count / 2), of: body.count, on: connection, thenClose: true)
            case let .stalled(body): send(200, body.prefix(body.count / 2), of: body.count, on: connection)
            }
        }
    }

    private func send(
        _ status: Int, _ body: Data, of length: Int, on connection: NWConnection, thenClose: Bool = false,
    ) {
        let head = "HTTP/1.1 \(status) Answer\r\nContent-Length: \(length)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in
            if thenClose {
                connection.cancel()
            }
        })
    }
}
