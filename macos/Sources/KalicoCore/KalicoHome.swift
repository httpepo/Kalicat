import Foundation

public enum ConfigFile: String, CaseIterable, Sendable {
    case masterCV = "master_cv.yaml"
    case profileRules = "profile_rules.yaml"
    case qaMemory = "qa_memory.yaml"
    case engine = "engine.yaml"
}

public struct KalicoHome: Equatable, Sendable {
    public let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    public init(environment: [String: String]) {
        if let override = environment["KALICO_HOME"] {
            folder = URL(filePath: override, directoryHint: .isDirectory)
        } else {
            folder = .applicationSupportDirectory.appending(path: "Kalico", directoryHint: .isDirectory)
        }
    }

    public var hasResume: Bool {
        FileManager.default.fileExists(atPath: url(of: .masterCV).path)
    }

    public func url(of file: ConfigFile) -> URL {
        folder.appending(path: "config/\(file.rawValue)")
    }

    var configFiles: [URL] {
        ConfigFile.allCases.map(url(of:))
    }

    var databaseFiles: [URL] {
        ["jobs.db", "jobs.db-wal"].map { folder.appending(path: "data/\($0)") }
    }

    public static func existingProject(in userHome: URL) -> URL? {
        ["Developer/kalico", "kalico"]
            .map { userHome.appending(path: $0, directoryHint: .isDirectory) }
            .first { KalicoHome(folder: $0).hasResume }
    }
}
