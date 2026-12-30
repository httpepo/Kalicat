import Foundation
@testable import KalicoCore

struct FakeBoard {
    enum Command: String {
        case read
        case move
        case note
        case add
        case remove
    }

    private static let script = #"""
    #!/bin/sh
    echo "$@" >> calls
    pause() {
        while [ -e "hold-$1" ]; do sleep 0.01; done
        if [ -e "refuse-$1" ]; then echo "Error: $(cat "refuse-$1")" >&2; exit 1; fi
    }
    board() {
        printf '{"schema":1,"generated_at":"2026-12-13T15:00:00-03:00","cooldown_days":120,"applications":['
        separator=
        for card in $(ls cards); do
            printf '%s{"id":%s,%s' "$separator" "$card" "$(cat cards/$card/details)"
            printf ',"column":"%s"' "$(cat cards/$card/column)"
            if [ -e cards/$card/expired ]; then printf ',"expired":true'; else printf ',"expired":false'; fi
            if [ -s cards/$card/note ]; then printf ',"note":"%s"' "$(cat cards/$card/note)"; fi
            printf '}'
            separator=,
        done
        printf ']}'
    }
    case "$2" in
    --json) answer=$(board); pause read; printf '%s' "$answer" ;;
    move) pause move; echo "$4" > "cards/$3/column"; rm -f "cards/$3/expired" ;;
    note) text=$(cat); pause note; printf '%s' "$text" > "cards/$3/note" ;;
    remove) pause remove; rm -r "cards/$3" ;;
    add)
        text=$(cat); pause add
        id=$(($(ls cards | sort -n | tail -1) + 1)); mkdir "cards/$id"
        printf '"company":"%s","title":"%s","channel":"manual","added_by_hand":true' "$4" "$6" > "cards/$id/details"
        printf ',"applied_at":"2026-12-13T15:00:00-03:00"' >> "cards/$id/details"
        echo sent > "cards/$id/column"
        printf '%s' "$text" > "cards/$id/note"
        echo "$id" ;;
    esac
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
        try FileManager.default.createDirectory(
            at: folder.url.appending(path: "cards"), withIntermediateDirectories: true,
        )
        engine = EngineClient(executable: executable, home: folder.url)
    }

    var calls: [String] {
        let lines = (try? String(contentsOf: file("calls"), encoding: .utf8))?.components(separatedBy: "\n") ?? []
        return lines.dropLast().map { $0.replacing("applications ", with: "") }
    }

    var edits: [String] {
        calls.filter { $0 != "--json" }
    }

    func put(
        _ id: Board.Card.ID, _ company: String, in column: Board.Column = .sent, note: String = "",
        byHand: Bool = false, resume: String? = nil, expired: Bool = false,
    ) throws {
        let details = """
        "company":"\(company)","title":"iOS Engineer","channel":"\(byHand ? "manual" : "lever")",\
        "applied_at":"2026-12-13T11:00:00-03:00","added_by_hand":\(byHand)\
        \(resume.map { ",\"resume_path\":\"\($0)\"" } ?? "")
        """
        try write(details, to: file("cards/\(id)/details"))
        try write(column.rawValue, to: file("cards/\(id)/column"))
        try write(note, to: file("cards/\(id)/note"))
        if expired {
            try write("", to: file("cards/\(id)/expired"))
        }
    }

    func column(of id: Board.Card.ID) throws -> String {
        try EngineProcess.text(Data(contentsOf: file("cards/\(id)/column")))
    }

    func note(of id: Board.Card.ID) throws -> String {
        try String(contentsOf: file("cards/\(id)/note"), encoding: .utf8)
    }

    func hold(_ command: Command) throws {
        try write("", to: file("hold-\(command.rawValue)"))
    }

    func release(_ command: Command) throws {
        try FileManager.default.removeItem(at: file("hold-\(command.rawValue)"))
    }

    func refuse(_ command: Command, _ reason: String) throws {
        try write(reason, to: file("refuse-\(command.rawValue)"))
    }

    func accept(_ command: Command) throws {
        try FileManager.default.removeItem(at: file("refuse-\(command.rawValue)"))
    }

    func file(_ path: String) -> URL {
        folder.url.appending(path: path)
    }

    func waitForCall(_ call: String, times: Int = 1) async throws {
        while calls.count(where: { $0 == call }) < times {
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}
