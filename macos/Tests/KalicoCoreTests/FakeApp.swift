import Foundation
@testable import KalicoCore

struct FakeApp {
    static let identifier = "com.jobengine.kalico"

    let url: URL

    static func make(_ version: String, identifier: String = identifier, at url: URL) async throws -> FakeApp {
        let app = FakeApp(url: url)
        let contents = url.appending(path: "Contents")
        let executable = contents.appending(path: "MacOS/Kalicat")
        for file in [executable, app.engine] {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
            )
            try FileManager.default.copyItem(at: URL(filePath: "/usr/bin/true"), to: file)
        }
        try write(version, to: app.example)
        let information = [
            "CFBundleIdentifier": identifier, "CFBundleExecutable": "Kalicat", "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": version,
        ]
        try PropertyListSerialization.data(fromPropertyList: information, format: .xml, options: 0)
            .write(to: contents.appending(path: "Info.plist"))
        try await run("/usr/bin/codesign", ["-f", "-s", "-", "--identifier", "engine-\(version)", app.engine.path])
        try await run("/usr/bin/codesign", ["-f", "-s", "-", url.path])
        return app
    }

    var engine: URL {
        url.appending(path: "Contents/Helpers/job-engine")
    }

    var example: URL {
        url.appending(path: "Contents/Resources/config/engine.example.yaml")
    }

    func contents() throws -> [Data] {
        try [engine, example, url.appending(path: "Contents/Info.plist")].map { try Data(contentsOf: $0) }
    }

    func isIntact() async -> Bool {
        await (try? run("/usr/bin/codesign", ["--verify", "--deep", "--strict", url.path])) != nil
    }

    func image() async throws -> Data {
        let folder = url.deletingLastPathComponent()
        let draft = folder.appendingPathExtension("draft.dmg")
        let image = folder.appendingPathExtension("dmg")
        try await run("/usr/bin/hdiutil", ["makehybrid", "-quiet", "-hfs", "-o", draft.path, folder.path])
        try await run("/usr/bin/hdiutil", ["convert", "-quiet", draft.path, "-format", "UDZO", "-o", image.path])
        try await run("/usr/bin/codesign", ["--sign", "-", image.path])
        return try Data(contentsOf: image)
    }
}

@discardableResult
func run(_ executable: String, _ arguments: [String]) async throws -> String {
    try await EngineProcess.text(EngineProcess(
        executable: URL(filePath: executable), home: .temporaryDirectory, arguments: arguments, timeout: .seconds(60),
    ).run())
}
