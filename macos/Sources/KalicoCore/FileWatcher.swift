import CoreServices
import Foundation

final class FileWatcher: @unchecked Sendable {
    private let names: Set<String>
    private let onChange: @Sendable () -> Void
    private let queue = DispatchQueue(label: "com.jobengine.kalico.file-watcher")
    private var stream: FSEventStreamRef?

    init?(files: [URL], under folder: URL, latency: TimeInterval, onChange: @escaping @Sendable () -> Void) {
        names = Set(files.map(\.lastPathComponent))
        self.onChange = onChange
        var context = FSEventStreamContext()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        let callback: FSEventStreamCallback = { _, info, _, paths, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<FileWatcher>.fromOpaque(info).takeUnretainedValue()
            let changed = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
            if changed.contains(where: { watcher.names.contains(URL(filePath: $0).lastPathComponent) }) {
                watcher.onChange()
            }
        }
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes
            | kFSEventStreamCreateFlagNoDefer
        guard
            let stream = FSEventStreamCreate(
                nil, callback, &context, [folder.path] as CFArray,
                FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency, FSEventStreamCreateFlags(flags),
            )
        else { return nil }
        self.stream = stream
        FSEventStreamSetDispatchQueue(stream, queue)
        guard FSEventStreamStart(stream) else {
            stop()
            return nil
        }
    }

    func stop() {
        queue.sync {
            guard let stream else { return }
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
    }
}

extension KalicoHome {
    public func databaseChanges(latency: TimeInterval = 1) -> AsyncStream<Void> {
        changes(to: databaseFiles, latency: latency)
    }

    public func configChanges(latency: TimeInterval = 1) -> AsyncStream<Void> {
        changes(to: configFiles, latency: latency)
    }

    public func resumeChanges(latency: TimeInterval = 1) -> AsyncStream<Void> {
        changes(to: [url(of: .masterCV)], latency: latency)
    }

    private func changes(to files: [URL], latency: TimeInterval) -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let watcher = FileWatcher(files: files, under: folder, latency: latency) { continuation.yield() }
            guard let watcher else {
                continuation.finish()
                return
            }
            continuation.onTermination = { _ in watcher.stop() }
        }
    }
}
