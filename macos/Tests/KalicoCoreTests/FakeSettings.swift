import Foundation
@testable import KalicoCore

struct FakeSettings {
    private static let script = #"""
    #!/bin/sh
    echo "$@" >> calls
    while [ -e "hold-$2" ]; do sleep 0.01; done
    if [ -e "refuse-$2" ]; then echo "Error: $(cat "refuse-$2")" >&2; exit 1; fi
    if [ "$2" = set ]; then
        shift 3
        for pair in "$@"; do
            if [ -e "refuse-$pair" ]; then echo "Error: $(cat "refuse-$pair")" >&2; exit 1; fi
        done
        for pair in "$@"; do
            name=${pair%%=*}; name=${name#*.}; value=${pair#*=}
            if grep -q "\"$name\":\"" settings.json; then value="\"$value\""; fi
            sed -E -i '' "s#\"$name\":(\"[^\"]*\"|[^,}]*)#\"$name\":$value#" settings.json
        done
    fi
    cat settings.json
    """#

    private static let settings = #"""
    {"schema":1,
    "application":{"max_per_day":20,"min_interval_minutes":20,"max_interval_minutes":40,"company_cooldown_days":120,
    "keep_awake":true},
    "alerts":{"mac_notification":true,"email":true},
    "llm":{"base_url":"http://127.0.0.1:8000","chat_model":"gemma-4-12B-it-oQ4e-mtp","timeout_seconds":300,
    "reranker_url":"","has_key":true},
    "browser":{"chrome_path":"","found":"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"},
    "mail":{"address":"ana.vagas@example.org","is_configured":true,"has_password":true}}
    """#

    let home: KalicoHome
    let engine: EngineClient
    private let folder: TemporaryFolder

    init() throws {
        folder = try TemporaryFolder()
        home = KalicoHome(folder: folder.url)
        let executable = folder.url.appending(path: "job-engine")
        try write(Self.script, to: executable)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: executable.path)
        try write(Self.settings, to: folder.url.appending(path: "settings.json"))
        engine = EngineClient(executable: executable, home: folder.url)
    }

    var calls: [String] {
        (try? String(contentsOf: file("calls"), encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
    }

    var changes: [String] {
        let command = "settings set --json "
        return calls.filter { $0.hasPrefix(command) }.map { $0.replacing(command, with: "") }
    }

    func edit(_ text: String, into new: String) throws {
        let settings = try String(contentsOf: file("settings.json"), encoding: .utf8)
        try write(settings.replacing(text, with: new), to: file("settings.json"))
        try write("# edited", to: home.url(of: .engine))
    }

    func hold(_ command: String) throws {
        try write("", to: file("hold-\(command)"))
    }

    func release(_ command: String) throws {
        try FileManager.default.removeItem(at: file("hold-\(command)"))
    }

    func refuse(_ what: String, _ reason: String) throws {
        try write(reason, to: file("refuse-\(what)"))
    }

    func accept(_ what: String) throws {
        try FileManager.default.removeItem(at: file("refuse-\(what)"))
    }

    private func file(_ path: String) -> URL {
        folder.url.appending(path: path)
    }
}
