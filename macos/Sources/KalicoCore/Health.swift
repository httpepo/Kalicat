import Foundation

public enum Health: Equatable, Sendable {
    case off
    case elsewhere(home: URL)
    case inAnotherApp(URL)
    case failed(stopped: [EngineStatus.Agent])
    case restarting
    case paused
    case running

    public init(_ status: EngineStatus, home: URL) {
        let agents = status.agents
        let stopped = agents.filter { $0.state == .off || $0.state == .failed }
        let otherHome = agents.compactMap(\.home)
            .map { URL(filePath: $0, directoryHint: .isDirectory) }
            .first { $0.resolvingSymlinksInPath().path != home.resolvingSymlinksInPath().path }
        if let otherHome {
            self = .elsewhere(home: otherHome)
        } else if agents.contains(where: { $0.state == .failed }) {
            self = .failed(stopped: stopped)
        } else if let otherProgram = agents.compactMap(\.otherProgram).first {
            self = .inAnotherApp(Self.app(of: URL(filePath: otherProgram, directoryHint: .notDirectory)))
        } else if stopped.count == agents.count {
            self = .off
        } else if !stopped.isEmpty {
            self = .failed(stopped: stopped)
        } else if agents.contains(where: { $0.state == .restarting }) {
            self = .restarting
        } else if status.isPaused {
            self = .paused
        } else {
            self = .running
        }
    }

    public var isOn: Bool {
        self != .off
    }

    private static func app(of program: URL) -> URL {
        sequence(first: program) { $0.path == "/" ? nil : $0.deletingLastPathComponent() }
            .first { $0.pathExtension == "app" } ?? program
    }

    public var canPause: Bool {
        switch self {
        case .off, .elsewhere: false
        case let .failed(stopped): !stopped.contains { $0.name == .apply }
        case .inAnotherApp, .restarting, .paused, .running: true
        }
    }
}
