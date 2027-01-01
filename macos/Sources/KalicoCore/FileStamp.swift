import Foundation

public struct FileStamp: Equatable, Sendable {
    private struct Version: Equatable {
        let size: Int
        let modifiedAt: Date
    }

    private let versions: [Version?]

    init(of files: [URL]) {
        versions = files.map { file in
            guard
                let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
                let size = attributes[.size] as? Int, size > 0,
                let modifiedAt = attributes[.modificationDate] as? Date
            else { return nil }
            return Version(size: size, modifiedAt: modifiedAt)
        }
    }
}

extension KalicoHome {
    public var databaseStamp: FileStamp {
        FileStamp(of: databaseFiles)
    }

    public var configStamp: FileStamp {
        FileStamp(of: configFiles)
    }

    public var jobStamp: FileStamp {
        FileStamp(of: databaseFiles + configFiles)
    }
}
