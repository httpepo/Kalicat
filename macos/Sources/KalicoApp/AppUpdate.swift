import AppKit
import KalicoCore

extension UpdateModel {
    private static let openAfterExit = """
    while /bin/kill -0 "$1" 2>/dev/null; do /bin/sleep 0.2; done; exec /usr/bin/open "$2"
    """

    static func ofThisApp(_ bundle: Bundle, _ environment: [String: String]) -> UpdateModel {
        let updates = UpdateModel(
            app: InstalledApp(bundle), releases: releases(environment),
            cameFromHomebrew: Homebrew.hasKalicat(in: homebrewPrefixes(environment)),
        ) {
            NSApplication.shared.terminateOutsideTheCurrentTask()
        }
        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: nil,
        ) { _ in
            MainActor.assumeIsolated {
                if updates.update?.step == .installed {
                    open(bundle.bundleURL)
                }
            }
        }
        return updates
    }

    private static func releases(_ environment: [String: String]) -> Releases {
        #if DEBUG
        if let server = environment["KALICO_GITHUB"] {
            return Releases(api: server, site: server)
        }
        #endif
        return .gitHub
    }

    private static func homebrewPrefixes(_ environment: [String: String]) -> [URL] {
        #if DEBUG
        if let prefix = environment["KALICO_HOMEBREW"] {
            return [URL(filePath: prefix)]
        }
        #endif
        return Homebrew.prefixes
    }

    private static func open(_ app: URL) {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = [
            "-c", openAfterExit, "sh", String(ProcessInfo.processInfo.processIdentifier), app.path,
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }
}
