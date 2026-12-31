import Foundation

public struct EngineSettings: Decodable, Equatable, Sendable {
    public struct Application: Decodable, Equatable, Sendable {
        public let maxPerDay: Int
        public let minIntervalMinutes: Int
        public let maxIntervalMinutes: Int
        public let companyCooldownDays: Int
        public let keepAwake: Bool
    }

    public struct Alerts: Decodable, Equatable, Sendable {
        public let macNotification: Bool
        public let email: Bool
    }

    public struct Model: Decodable, Equatable, Sendable {
        public let baseUrl: String
        public let chatModel: String
        public let timeoutSeconds: Int
        public let rerankerUrl: String
        public let hasKey: Bool
    }

    public struct Browser: Decodable, Equatable, Sendable {
        public let chromePath: String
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

    public let application: Application
    public let alerts: Alerts
    public let model: Model
    public let browser: Browser
    public let mail: Mail

    public static func decode(_ data: Data) throws(EngineError) -> EngineSettings {
        try EngineJSON.decode(EngineSettings.self, from: data)
    }
}

public enum SettingChange: Equatable, Sendable {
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
}

extension EngineClient {
    public func settings() async throws(EngineError) -> EngineSettings {
        try await .decode(run(["settings", "show", "--json"], timeout: timeout))
    }

    public func change(_ change: SettingChange) async throws(EngineError) -> EngineSettings {
        try await .decode(run(["settings", "set", "--json"] + change.pairs, timeout: timeout))
    }
}
