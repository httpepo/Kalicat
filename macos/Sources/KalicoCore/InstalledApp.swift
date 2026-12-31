import Foundation
import os

public struct InstalledApp: Sendable {
    private static let log = Logger(subsystem: "com.jobengine.kalico", category: "update")
    private static let diskutil = URL(filePath: "/usr/sbin/diskutil")
    private static let name = "Kalicat.app"

    let version: AppVersion
    let url: URL
    let trust: UpdateTrust

    func makeWorkFolder() throws(UpdateError) -> URL {
        let folder = url.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: folder.path) else {
            throw UpdateError(.install, "Sem permissão para mudar \(folder.path).")
        }
        do {
            return try FileManager.default.url(
                for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true,
            )
        } catch {
            throw UpdateError(.install, error.localizedDescription)
        }
    }

    @concurrent
    func install(_ image: URL, version: AppVersion) async throws(UpdateError) {
        try trust.checkImage(image)
        let copy = image.deletingLastPathComponent().appending(path: Self.name)
        try await copyApp(from: image, to: copy)
        try trust.checkApp(copy, version: version)
        do {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: copy, options: .usingNewMetadataOnly)
        } catch {
            throw UpdateError(.install, error.localizedDescription)
        }
    }

    private func copyApp(from image: URL, to copy: URL) async throws(UpdateError) {
        do {
            let volume = image.deletingLastPathComponent().appending(path: "Volume")
            try FileManager.default.createDirectory(at: volume, withIntermediateDirectories: false)
            let mountPoint = try volume.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath ?? volume.path
            try await diskutil([
                "image", "attach", "--readOnly", "--nobrowse", "--mountPoint", mountPoint, image.path,
            ])
            let copied = Result { try FileManager.default.copyItem(at: volume.appending(path: Self.name), to: copy) }
            await eject(mountPoint)
            try copied.get()
        } catch {
            throw UpdateError(.prepare, (error as? EngineError)?.explanation ?? error.localizedDescription)
        }
    }

    private func eject(_ mountPoint: String) async {
        do throws(EngineError) {
            try await diskutil(["eject", "force", mountPoint])
        } catch {
            Self.log.error("eject: \(error.explanation, privacy: .public)")
        }
    }

    private func diskutil(_ arguments: [String]) async throws(EngineError) {
        _ = try await EngineProcess(
            executable: Self.diskutil, home: .temporaryDirectory, arguments: arguments, timeout: .seconds(60),
        ).run()
    }
}

extension InstalledApp {
    public init?(_ bundle: Bundle) {
        guard
            let version = bundle.shortVersion.flatMap(AppVersion.init),
            let trust = UpdateTrust.ofRunningApp()
        else { return nil }
        self.init(version: version, url: bundle.bundleURL, trust: trust)
    }
}
