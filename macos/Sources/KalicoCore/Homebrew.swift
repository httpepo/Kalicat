import Foundation

public enum Homebrew {
    public static let prefixes = ["/opt/homebrew", "/usr/local"].map { URL(filePath: $0, directoryHint: .isDirectory) }

    public static func hasKalicat(in prefixes: [URL]) -> Bool {
        prefixes.contains { FileManager.default.fileExists(atPath: $0.appending(path: "Caskroom/kalicat").path) }
    }
}
