import Foundation
import Observation
import os

@MainActor
@Observable
public final class UpdateModel {
    private enum Key {
        static let channel = "updateChannel"
        static let looksAlone = "looksForUpdates"
    }

    private nonisolated static let log = Logger(subsystem: "com.jobengine.kalico", category: "update")

    public private(set) var update: Update?
    public private(set) var answer: UpdateAnswer?
    public private(set) var latest: UpdateAnswer?
    public private(set) var isAsking = false
    public let cameFromHomebrew: Bool
    private var chosenChannel: UpdateChannel?

    public var looksAlone: Bool {
        didSet {
            defaults.set(looksAlone, forKey: Key.looksAlone)
            if looksAlone, !oldValue {
                Task { await look() }
            }
        }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let app: InstalledApp?
    @ObservationIgnored private let releases: Releases
    @ObservationIgnored private let interval: Duration
    @ObservationIgnored private let quit: @MainActor () -> Void
    @ObservationIgnored private var work: Task<Void, Never>?

    public init(
        app: InstalledApp?,
        releases: Releases,
        cameFromHomebrew: Bool = false,
        defaults: UserDefaults = .standard,
        interval: Duration = .seconds(6 * 60 * 60),
        quit: @escaping @MainActor () -> Void,
    ) {
        self.app = app
        self.releases = releases
        self.cameFromHomebrew = cameFromHomebrew
        self.defaults = defaults
        self.interval = interval
        self.quit = quit
        chosenChannel = defaults.string(forKey: Key.channel).flatMap(UpdateChannel.init)
        looksAlone = defaults.object(forKey: Key.looksAlone) as? Bool ?? true
    }

    public var channel: UpdateChannel {
        get { cameFromHomebrew ? chosenChannel ?? .homebrew : .app }
        set {
            chosenChannel = newValue
            defaults.set(newValue.rawValue, forKey: Key.channel)
            if channel == .homebrew {
                stopInstalling()
            }
            update?.channel = channel
        }
    }

    public var releasesPage: URL? {
        URL(string: releases.page)
    }

    public var canAsk: Bool {
        !isAsking && update?.isBusy != true
    }

    public var isShowingAnswer: Bool {
        get { answer != nil }
        set {
            if !newValue {
                answer = nil
            }
        }
    }

    public func follow() async {
        while !Task.isCancelled {
            if looksAlone {
                await look()
            }
            try? await Task.sleep(for: interval)
        }
    }

    public func ask() async {
        if await lookAgain() {
            answer = latest
        }
    }

    @discardableResult
    public func lookAgain() async -> Bool {
        guard canAsk else { return false }
        isAsking = true
        await look()
        isAsking = false
        return true
    }

    public func start() {
        guard let app, let update, update.channel == .app, !update.isBusy else { return }
        self.update?.step = .downloading(fraction: 0)
        work = Task { await install(update.version, over: app) }
    }

    public func cancel() {
        guard case .downloading = update?.step else { return }
        work?.cancel()
        update?.step = .available
    }

    public func quitAndOpen() {
        guard update?.step == .installed else { return }
        quit()
    }

    private func look() async {
        guard let app else {
            latest = .builtHere
            return
        }
        do throws(UpdateError) {
            let answer: UpdateAnswer = switch try await releases.latest() {
            case nil: .nothingPublished
            case let version? where version > app.version: .found(Update(version: version, channel: channel))
            case .some: .upToDate(app.version)
            }
            latest = answer
            if update?.isBusy != true {
                update = if case let .found(update) = answer { update } else { nil }
            }
        } catch {
            Self.log.error("\(String(describing: error), privacy: .public)")
            latest = .failed(error)
        }
    }

    private func stopInstalling() {
        cancel()
        if update?.failure != nil {
            update?.step = .available
        }
    }

    private func install(_ version: AppVersion, over app: InstalledApp) async {
        do throws(UpdateError) {
            let folder = try app.makeWorkFolder()
            defer { try? FileManager.default.removeItem(at: folder) }
            let image = folder.appending(path: "Kalicat.dmg")
            try await download(version, to: image)
            guard !Task.isCancelled else { return }
            update?.step = .installing
            try await app.install(image, version: version)
            update?.step = .installed
            quit()
        } catch {
            guard !Task.isCancelled else { return }
            Self.log.error("\(String(describing: error), privacy: .public)")
            update?.step = .failed(error)
        }
    }

    private func download(_ version: AppVersion, to image: URL) async throws(UpdateError) {
        let (fractions, progress) = AsyncStream.makeStream(of: Double.self, bufferingPolicy: .bufferingNewest(1))
        async let outcome = releases.download(version, to: image, progress: progress)
        for await fraction in fractions where !Task.isCancelled {
            update?.step = .downloading(fraction: fraction)
        }
        try await outcome.get()
    }
}
