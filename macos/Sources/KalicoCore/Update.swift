public enum UpdateChannel: String, CaseIterable, Sendable {
    case app
    case homebrew

    public var command: String? {
        switch self {
        case .app: nil
        case .homebrew: "brew upgrade --cask kalicat"
        }
    }
}

public struct Update: Equatable, Sendable {
    public enum Step: Equatable, Sendable {
        case available
        case downloading(fraction: Double)
        case installing
        case installed
        case failed(UpdateError)
    }

    public let version: AppVersion
    public internal(set) var channel = UpdateChannel.app
    public internal(set) var step = Step.available

    var failure: UpdateError? {
        if case let .failed(error) = step { error } else { nil }
    }

    var isBusy: Bool {
        switch step {
        case .available, .failed: false
        case .downloading, .installing, .installed: true
        }
    }
}

public enum UpdateAnswer: Equatable, Sendable {
    case found(Update)
    case upToDate(AppVersion)
    case nothingPublished
    case failed(UpdateError)
    case builtHere
}

public struct UpdateError: Error, Equatable, Sendable {
    public enum Step: Sendable {
        case check
        case download
        case trust
        case prepare
        case install
    }

    public let step: Step
    public let reason: String

    init(_ step: Step, _ reason: String) {
        self.step = step
        self.reason = reason
    }
}
