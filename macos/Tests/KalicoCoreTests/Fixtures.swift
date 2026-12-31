import Foundation
@testable import KalicoCore

enum Golden {
    static let repository = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()

    static func data(_ name: String) throws -> Data {
        try Data(contentsOf: repository.appending(path: "internal/cli/testdata/\(name).golden.json"))
    }

    static func status() throws -> EngineStatus {
        try .decode(data("status"))
    }
}

let anaHome = "/Users/ana/Library/Application Support/Kalico"

func date(_ iso: String) throws -> Date {
    try Date(iso, strategy: .iso8601)
}

func phrasing(at iso: String = "2026-12-13T18:00:00Z") throws -> Phrasing {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo") ?? .gmt
    calendar.locale = Locale(identifier: "pt_BR")
    return try Phrasing(now: date(iso), locale: Locale(identifier: "pt_BR"), calendar: calendar)
}

let formerEngine = "/Applications/Kalico.app/Contents/Helpers/job-engine"

func agent(
    _ name: String, _ state: String, home: String? = anaHome, otherProgram: String? = nil, error: String? = nil,
) -> [String: Any] {
    ["name": name, "state": state, "home": home, "other_program": otherProgram, "error": error]
        .compactMapValues(\.self)
}

var bothOff: [[String: Any]] {
    [agent("collect", "off", home: nil), agent("apply", "off", home: nil)]
}

var bothRunning: [[String: Any]] {
    [agent("collect", "running"), agent("apply", "running")]
}

func quietStatus(_ changes: [String: Any] = [:]) throws -> EngineStatus {
    let quiet: [String: Any] = [
        "schema": 1,
        "generated_at": "2026-12-13T15:00:00-03:00",
        "timezone": "America/Sao_Paulo",
        "agents": bothRunning,
        "cycle": NSNull(),
        "paused_since": NSNull(),
        "next_application_at": NSNull(),
        "quota": ["day": "2026-12-13", "submitted": 0, "max_per_day": 20],
        "day": ["starts_at": "2026-12-13T00:00:00-03:00", "applications": [], "searches": []],
        "counts": [],
        "queue": [],
        "review": [],
        "failed": [],
        "applications": [],
        "sources": [],
        "breakers": [],
        "boards": [:],
        "visa_sponsors": 0,
        "missing_skills": [],
        "activity": [],
        "replies": [],
    ]
    let object = quiet.merging(changes) { _, new in new }
    return try .decode(JSONSerialization.data(withJSONObject: object))
}

func job(_ company: String, _ changes: [String: Any] = [:]) -> [String: Any] {
    let job: [String: Any] = [
        "id": company.hashValue, "status": "QUEUED", "company": company, "title": "iOS Engineer", "score": 0.5,
        "region": "EU", "link": "https://jobs.example.com/1", "posted_at": "2026-12-13T09:00:00-03:00", "reason": "",
    ]
    return job.merging(changes) { _, new in new }
}

func failedJob(_ company: String, afterSubmit: Bool) -> [String: Any] {
    job(company, ["status": "FAILED", "requeues": 0, "after_submit": afterSubmit])
}

final class TemporaryFolder: Sendable {
    let url = FileManager.default.temporaryDirectory.appending(
        path: "kalico-\(UUID().uuidString)", directoryHint: .isDirectory,
    )

    init() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }
}

func write(_ text: String, to file: URL) throws {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(text.utf8).write(to: file, options: .atomic)
}
