import Foundation
@testable import KalicoCore

struct FakeSetup {
    private static let script = #"""
    #!/bin/sh
    echo "$*" >> calls
    while [ -e "hold-$1" ]; do sleep 0.01; done
    if [ -e "refuse-$1-$2" ]; then echo "Error: $(cat "refuse-$1-$2")" >&2; exit 1; fi
    case "$1 $2" in
    "settings show") cat settings.json ;;
    "settings set") sed "s/\"max_per_day\" *: *[0-9]*/\"max_per_day\":${4#*=}/" settings.json > new.json; mv new.json settings.json
        cat settings.json ;;
    "rules set") { printf '{"schema":1,'; tail -c +2; } > rules.json; cat rules.json ;;
    "rules show") cat rules.json ;;
    "models --json") cat models.json ;;
    "secret set") cat > secret; mv models-with-key.json models.json ;;
    "mail connect") cat > login.json; cat account.json ;;
    "mail check") cat account.json ;;
    "cv show") cat cv.json ;;
    "onboard --json") cat onboard.json ;;
    esac
    """#

    let home: KalicoHome
    let engine: EngineClient
    private let folder: TemporaryFolder

    init() throws {
        folder = try TemporaryFolder()
        home = KalicoHome(folder: folder.url.appending(path: "home", directoryHint: .isDirectory))
        let executable = folder.url.appending(path: "job-engine")
        try write(Self.script, to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        engine = EngineClient(executable: executable, home: home.folder)
        try write("", to: file("calls"))
        try settings()
        try models(.ready)
        try answer("rules.json", [
            "terms": ["Swift", "iOS"],
            "places": [
                ["id": "remote:Brazil", "kind": "remote", "name": "Brazil", "is_on": true],
                ["id": "onsite:Curitiba", "kind": "onsite", "name": "Curitiba", "is_on": false],
            ],
            "monthly_salary": [
                ["currency": "BRL", "amount": 13000, "is_required": true],
                ["currency": "USD", "amount": 6000, "is_required": true],
            ],
        ])
        try answer("account.json", ["address": "ana@vagas.dev", "imap_host": "", "smtp_host": ""])
        try Golden.data("cv").write(to: file("cv.json"))
        try problems()
    }

    var calls: [String] {
        let log = try? String(contentsOf: file("calls"), encoding: .utf8)
        return (log ?? "").split(separator: "\n").map(String.init)
    }

    func file(_ name: String) -> URL {
        home.folder.appending(path: name)
    }

    func text(_ name: String) throws -> String {
        try String(contentsOf: file(name), encoding: .utf8)
    }

    func project(_ name: String, resume: String = "master_cv.yaml") throws -> URL {
        let project = folder.url.appending(path: name, directoryHint: .isDirectory)
        try write("personal: {}", to: project.appending(path: "config/\(resume)"))
        return project
    }

    func settings(hasKey: Bool = true, address: String = "ana@vagas.dev", hasPassword: Bool = true) throws {
        try answer("settings.json", [
            "application": [
                "max_per_day": 20, "min_interval_minutes": 20, "max_interval_minutes": 40,
                "company_cooldown_days": 120, "keep_awake": true,
            ],
            "alerts": ["mac_notification": true, "email": true],
            "llm": [
                "base_url": "http://127.0.0.1:8000", "chat_model": "gemma-4-12B-it-oQ4e-mtp", "timeout_seconds": 300,
                "reranker_url": "", "has_key": hasKey,
            ],
            "browser": ["chrome_path": "", "found": ""],
            "mail": ["address": address, "is_configured": hasPassword, "has_password": hasPassword],
        ])
    }

    func models(
        _ state: ModelList.State, current: String = "gemma-4-12B-it-oQ4e-mtp",
        downloaded: [String] = ["gemma-4-12B-it-oQ4e-mtp", "Qwen3-14B-4bit"], in file: String = "models.json",
    ) throws {
        try answer(file, [
            "state": state.rawValue, "detail": "", "current": current, "recommended": "gemma-4-12B-it-oQ4e-mtp",
            "models": state == .ready ? downloaded : [],
        ])
    }

    func problems(_ subjects: SetupCheck.Subject...) throws {
        try answer("onboard.json", [
            "checks": subjects.map { ["id": $0.rawValue, "state": "problem", "detail": "\($0.rawValue) is wrong"] },
        ])
    }

    func refuse(_ command: String, _ reason: String) throws {
        try write(reason, to: file("refuse-\(command)"))
    }

    func accept(_ command: String) throws {
        try FileManager.default.removeItem(at: file("refuse-\(command)"))
    }

    private func answer(_ name: String, _ object: [String: Any]) throws {
        let answer = object.merging(["schema": 1]) { _, new in new }
        try write(String(decoding: JSONSerialization.data(withJSONObject: answer), as: UTF8.self), to: file(name))
    }
}
