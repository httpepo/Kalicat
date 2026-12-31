import Foundation
import Observation
import os

@MainActor
@Observable
public final class UpdateModel {
    private nonisolated static let log = Logger(subsystem: "com.jobengine.kalico", category: "update")

    public private(set) var update: Update?
    public private(set) var answer: UpdateAnswer?
    private var isAsking = false

    @ObservationIgnored private let app: InstalledApp?
    @ObservationIgnored private let releases: Releases
    @ObservationIgnored private let interval: Duration
    @ObservationIgnored private let quit: @MainActor () -> Void
    @ObservationIgnored private var work: Task<Void, Never>?

    public init(
        app: InstalledApp?,
        releases: Releases,
        interval: Duration = .seconds(6 * 60 * 60),
        quit: @escaping @MainActor () -> Void,
    ) {
        self.app = app
        self.releases = releases
        self.interval = interval
        self.quit = quit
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
            _ = await look()
            try? await Task.sleep(for: interval)
        }
    }

    public func ask() async {
        guard canAsk else { return }
        isAsking = true
        answer = await look()
        isAsking = false
    }

    public func start() {
        guard let app, let update, !update.isBusy else { return }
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

    private func look() async -> UpdateAnswer {
        guard let app else { return .builtHere }
        let answer: UpdateAnswer
        do throws(UpdateError) {
            answer = switch try await releases.latest() {
            case nil: .nothingPublished
            case let latest? where latest > app.version: .found(latest)
            case .some: .upToDate(app.version)
            }
        } catch {
            Self.log.error("\(String(describing: error), privacy: .public)")
            return .failed(error)
        }
        if update?.isBusy != true {
            update = if case let .found(version) = answer { Update(version: version) } else { nil }
        }
        return answer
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
