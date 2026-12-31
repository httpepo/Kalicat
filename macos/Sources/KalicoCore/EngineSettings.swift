import Foundation

public struct EngineSettings: Decodable, Equatable, Sendable {
    public struct Application: Decodable, Equatable, Sendable {
        public internal(set) var maxPerDay: Int
        public internal(set) var minIntervalMinutes: Int
        public internal(set) var maxIntervalMinutes: Int
        public internal(set) var companyCooldownDays: Int
        public internal(set) var keepAwake: Bool
    }

    public struct Alerts: Decodable, Equatable, Sendable {
        public internal(set) var macNotification: Bool
        public internal(set) var email: Bool
    }

    public struct Model: Decodable, Equatable, Sendable {
        public internal(set) var baseUrl: String
        public internal(set) var chatModel: String
        public internal(set) var timeoutSeconds: Int
        public internal(set) var rerankerUrl: String
        public let hasKey: Bool
    }

    public struct Browser: Decodable, Equatable, Sendable {
        public internal(set) var chromePath: String
        public let found: String
    }

    public struct Mail: Decodable, Equatable, Sendable {
        public let address: String
        public let isConfigured: Bool
        public let hasPassword: Bool
    }

    private enum CodingKeys: String, CodingKey {
        case application
        case alerts
        case model = "llm"
        case browser
        case mail
    }

    public internal(set) var application: Application
    public internal(set) var alerts: Alerts
    public internal(set) var model: Model
    public internal(set) var browser: Browser
    public let mail: Mail

    public static func decode(_ data: Data) throws(EngineError) -> EngineSettings {
        try EngineJSON.decode(EngineSettings.self, from: data)
    }
}

public enum SettingChange: Equatable, Sendable {
    public enum Subject: Sendable {
        case applicationsPerDay
        case minutesBetweenApplications
        case companyCooldownDays
        case keepsTheMacAwake
        case macAlerts
        case emailAlerts
        case modelAddress
        case model
        case answerTimeout
        case rerankerAddress
        case chrome
    }

    case applicationsPerDay(Int)
    case minutesBetweenApplications(ClosedRange<Int>)
    case companyCooldownDays(Int)
    case keepsTheMacAwake(Bool)
    case macAlerts(Bool)
    case emailAlerts(Bool)
    case modelAddress(String)
    case model(String)
    case answerTimeout(seconds: Int)
    case rerankerAddress(String)
    case chrome(path: String)

    public var subject: Subject {
        switch self {
        case .applicationsPerDay: .applicationsPerDay
        case .minutesBetweenApplications: .minutesBetweenApplications
        case .companyCooldownDays: .companyCooldownDays
        case .keepsTheMacAwake: .keepsTheMacAwake
        case .macAlerts: .macAlerts
        case .emailAlerts: .emailAlerts
        case .modelAddress: .modelAddress
        case .model: .model
        case .answerTimeout: .answerTimeout
        case .rerankerAddress: .rerankerAddress
        case .chrome: .chrome
        }
    }

    var pairs: [String] {
        switch self {
        case let .applicationsPerDay(count): ["application.max_per_day=\(count)"]
        case let .minutesBetweenApplications(range):
            [
                "application.min_interval_minutes=\(range.lowerBound)",
                "application.max_interval_minutes=\(range.upperBound)",
            ]
        case let .companyCooldownDays(days): ["application.company_cooldown_days=\(days)"]
        case let .keepsTheMacAwake(isOn): ["application.keep_awake=\(isOn)"]
        case let .macAlerts(isOn): ["alerts.mac_notification=\(isOn)"]
        case let .emailAlerts(isOn): ["alerts.email=\(isOn)"]
        case let .modelAddress(address): ["llm.base_url=\(address)"]
        case let .model(name): ["llm.chat_model=\(name)"]
        case let .answerTimeout(seconds): ["llm.timeout_seconds=\(seconds)"]
        case let .rerankerAddress(address): ["llm.reranker_url=\(address)"]
        case let .chrome(path): ["browser.chrome_path=\(path)"]
        }
    }

    func apply(to settings: inout EngineSettings) {
        switch self {
        case let .applicationsPerDay(count): settings.application.maxPerDay = count
        case let .minutesBetweenApplications(range):
            settings.application.minIntervalMinutes = range.lowerBound
            settings.application.maxIntervalMinutes = range.upperBound
        case let .companyCooldownDays(days): settings.application.companyCooldownDays = days
        case let .keepsTheMacAwake(isOn): settings.application.keepAwake = isOn
        case let .macAlerts(isOn): settings.alerts.macNotification = isOn
        case let .emailAlerts(isOn): settings.alerts.email = isOn
        case let .modelAddress(address): settings.model.baseUrl = address
        case let .model(name): settings.model.chatModel = name
        case let .answerTimeout(seconds): settings.model.timeoutSeconds = seconds
        case let .rerankerAddress(address): settings.model.rerankerUrl = address
        case let .chrome(path): settings.browser.chromePath = path
        }
    }
}

extension EngineClient {
    public func settings() async throws(EngineError) -> EngineSettings {
        try await .decode(run(["settings", "show", "--json"], timeout: timeout))
    }

    public func change(_ change: SettingChange) async throws(EngineError) -> EngineSettings {
        try await .decode(run(["settings", "set", "--json"] + change.pairs, timeout: timeout))
    }
}
