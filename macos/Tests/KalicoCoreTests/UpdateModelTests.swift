import Foundation
@testable import KalicoCore
import Testing

@MainActor
private final class Quits {
    var count = 0
}

private struct Published {
    static let version = Task { try await Published() }

    let contents: [Data]
    let image: Data

    private init() async throws {
        let folder = try TemporaryFolder()
        let app = try await FakeApp.make("v1.3.0", at: folder.url.appending(path: "Published/Kalicat.app"))
        contents = try app.contents()
        image = try await app.image()
        withExtendedLifetime(folder) {}
    }
}

@MainActor
struct UpdateModelTests {
    private static let developerID = "anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists"

    private let folder: TemporaryFolder
    private let gitHub: FakeGitHub
    private let installed: FakeApp
    private let quits = Quits()
    private let preferences: TemporaryFolder

    init() async throws {
        folder = try TemporaryFolder()
        preferences = try TemporaryFolder()
        gitHub = try await FakeGitHub()
        installed = try await .make("v1.2.0", at: folder.url.appending(path: "Applications/Meu Kalicat.app"))
    }

    private func model(
        trust: UpdateTrust = .anySignedKalico, cameFromHomebrew: Bool = false, interval: Duration = .seconds(3600),
    ) throws -> UpdateModel {
        let app = try InstalledApp(version: version("1.2.0"), url: installed.url, trust: trust)
        let defaults = UserDefaults(suiteName: preferences.url.appending(path: "updates").path)
        return try UpdateModel(
            app: app, releases: gitHub.releases, cameFromHomebrew: cameFromHomebrew, defaults: #require(defaults),
            interval: interval,
        ) { [quits] in quits.count += 1 }
    }

    private func wait(until isDone: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(60)
        while !isDone() {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    private func failure(_ model: UpdateModel) async throws -> UpdateError? {
        try await wait { model.update?.failure != nil }
        return model.update?.failure
    }

    @Test func whoAsksIsAlwaysAnswered() async throws {
        let model = try model()

        await model.ask()
        #expect(model.answer == .nothingPublished)

        for (published, answer) in try [
            ("1.3.0", UpdateAnswer.found(Update(version: version("1.3.0")))),
            ("1.2.0", .upToDate(version("1.2.0"))),
            ("1.1.9", .upToDate(version("1.2.0"))),
        ] {
            try gitHub.publish(published)
            await model.ask()
            #expect(model.answer == answer)
        }

        gitHub.stop()
        await model.ask()
        guard case .failed = model.answer else {
            Issue.record("no network was answered with \(String(describing: model.answer))")
            return
        }
        #expect(model.canAsk)
    }

    @Test func aCopyBuiltOnThisMacNeverAsksGitHub() async throws {
        try gitHub.publish("1.3.0")
        let model = UpdateModel(app: nil, releases: gitHub.releases) { [quits] in quits.count += 1 }

        let following = Task { await model.follow() }
        try await Task.sleep(for: .milliseconds(200))
        following.cancel()
        #expect(model.answer == nil)
        await model.ask()

        #expect(model.answer == .builtHere)
        #expect(model.update == nil)
        #expect(gitHub.requests.isEmpty)
    }

    @Test func lookingFromTheSettingsAnswersThereAndNotInADialog() async throws {
        let model = try model()

        await model.lookAgain()
        #expect(model.latest == .nothingPublished)

        try gitHub.publish("1.3.0")
        await model.lookAgain()
        #expect(model.update?.version == (try version("1.3.0")))
        #expect(model.answer == nil)
    }

    @Test func anAppToldNotToLookAloneOnlyLooksWhenAsked() async throws {
        let model = try model(interval: .milliseconds(20))
        model.looksAlone = false
        let following = Task { await model.follow() }
        defer { following.cancel() }
        try await Task.sleep(for: .milliseconds(200))
        #expect(gitHub.requests.isEmpty)

        await model.ask()
        #expect(gitHub.requests.count == 1)

        model.looksAlone = true
        try await wait { gitHub.requests.count >= 3 }
    }

    @Test func anAppFromHomebrewTellsAndNeverInstalls() async throws {
        try await gitHub.publish("1.3.0", .reply(200, Published.version.value.image))
        let before = try installed.contents()
        let model = try model(cameFromHomebrew: true)
        await model.ask()
        #expect(model.update?.channel == .homebrew)

        model.start()
        try await Task.sleep(for: .milliseconds(200))

        #expect(model.update?.step == .available)
        #expect(gitHub.requests == [FakeGitHub.latest])
        #expect(try installed.contents() == before)
        #expect(quits.count == 0)
    }

    @Test func goingBackToHomebrewStopsTheDownload() async throws {
        try gitHub.publish("1.3.0", .stalled(Data(count: 20_000_000)))
        let model = try model(cameFromHomebrew: true)
        model.channel = .app
        await model.ask()
        model.start()
        try await wait { if case let .downloading(fraction) = model.update?.step { fraction > 0.3 } else { false } }

        model.channel = .homebrew

        #expect(model.update == (try Update(version: version("1.3.0"), channel: .homebrew)))
        #expect(quits.count == 0)
    }

    @Test func homebrewIsNotAChoiceForAnAppThatDidNotComeFromIt() throws {
        let model = try model()

        model.channel = .homebrew

        #expect(model.channel == .app)
    }

    @Test func theChoicesAreKeptForTheNextTime() throws {
        let first = try model(cameFromHomebrew: true)
        #expect(first.channel == .homebrew)
        #expect(first.looksAlone)
        first.channel = .app
        first.looksAlone = false

        let next = try model(cameFromHomebrew: true)
        #expect(next.channel == .app)
        #expect(!next.looksAlone)
    }

    @Test func theAppLooksAgainWhileItIsOpenAndSaysNothing() async throws {
        let model = try model(interval: .milliseconds(20))
        let following = Task { await model.follow() }
        defer { following.cancel() }
        try await wait { gitHub.requests.count >= 3 }
        #expect(model.update == nil)

        try gitHub.publish("1.3.0")
        try await wait { model.update?.step == .available }

        #expect(model.answer == nil)
    }

    @Test func oneClickInstallsTheNewVersionInTheSamePlace() async throws {
        let published = try await Published.version.value
        try gitHub.publish("1.3.0", .reply(200, published.image))
        let model = try model()
        await model.ask()

        model.start()
        try await wait { model.update?.step == .installed }

        #expect(try installed.contents() == published.contents)
        try UpdateTrust.anySignedKalico.checkApp(installed.url, version: version("1.3.0"))
        #expect(quits.count == 1)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.url.path) == ["Applications"])
    }

    @Test func aRefusedQuitKeepsTheNewVersionUntilTheNextOne() async throws {
        try await gitHub.publish("1.3.0", .reply(200, Published.version.value.image))
        let model = try model(interval: .milliseconds(20))
        await model.ask()
        model.start()
        try await wait { model.update?.step == .installed }

        #expect(!model.canAsk)
        model.start()
        model.cancel()
        let before = gitHub.requests.count
        let following = Task { await model.follow() }
        defer { following.cancel() }
        try await wait { gitHub.requests.count >= before + 3 }
        #expect(model.update?.step == .installed)

        model.quitAndOpen()
        #expect(quits.count == 2)
    }

    @Test func aCutDownloadChangesNothingAndCanBeTriedAgain() async throws {
        let image = try await Published.version.value.image
        let before = try installed.contents()
        try gitHub.publish("1.3.0", .cut(image))
        let model = try model()
        await model.ask()

        model.start()
        #expect(try await failure(model)?.step == .download)
        #expect(try installed.contents() == before)
        #expect(quits.count == 0)

        try gitHub.publish("1.3.0", .reply(200, image))
        model.start()
        try await wait { model.update?.step == .installed }
        #expect(quits.count == 1)
    }

    @Test func aReleaseThatLostItsImageSaysSo() async throws {
        try gitHub.publish("1.3.0")
        let model = try model()
        await model.ask()

        model.start()

        #expect(try await failure(model) == UpdateError(.download, "HTTP 404"))
    }

    @Test func aCancelledDownloadChangesNothingAndCanStartAgain() async throws {
        let image = try await Published.version.value.image
        let before = try installed.contents()
        try gitHub.publish("1.3.0", .stalled(Data(count: 20_000_000)))
        let model = try model()
        await model.ask()

        model.start()
        try await wait { if case let .downloading(fraction) = model.update?.step { fraction > 0.3 } else { false } }
        #expect(!model.canAsk)
        model.cancel()
        #expect(model.update?.step == .available)

        try gitHub.publish("1.3.0", .reply(200, image))
        try await Task.sleep(for: .milliseconds(200))
        #expect(model.update?.step == .available)
        #expect(try installed.contents() == before)
        #expect(quits.count == 0)

        model.start()
        try await wait { model.update?.step == .installed }
    }

    @Test func aCancelAfterTheLastByteStillCancels() async throws {
        try await gitHub.publish("1.3.0", .reply(200, Published.version.value.image))
        let before = try installed.contents()
        let model = try model()
        await model.ask()

        model.start()
        for _ in 0 ..< 3 {
            await Task.yield()
        }
        usleep(500_000)
        #expect(gitHub.requests.count == 2)
        model.cancel()
        try await Task.sleep(for: .seconds(2))

        #expect(model.update?.step == .available)
        #expect(try installed.contents() == before)
        #expect(quits.count == 0)
    }

    @Test func anImageSignedBySomeoneElseIsRefused() async throws {
        try await gitHub.publish("1.3.0", .reply(200, Published.version.value.image))
        let before = try installed.contents()
        let model = try model(trust: UpdateTrust(imageRequirement: Self.developerID, appRequirement: "always"))
        await model.ask()

        model.start()

        #expect(try await failure(model)?.step == .trust)
        #expect(try installed.contents() == before)
        #expect(quits.count == 0)
    }

    @Test func anImageWithAnotherAppIsRefused() async throws {
        let other = try await FakeApp.make(
            "v1.3.0", identifier: "com.example.kalico", at: folder.url.appending(path: "Other/Kalicat.app"),
        )
        try await gitHub.publish("1.3.0", .reply(200, other.image()))
        let before = try installed.contents()
        let model = try model()
        await model.ask()

        model.start()

        #expect(try await failure(model)?.step == .trust)
        #expect(try installed.contents() == before)
        #expect(await installed.isIntact())
        #expect(quits.count == 0)
    }

    @Test(arguments: ["1.3.0", "1.4.0"])
    func theImageIsNeverLeftMounted(_ expected: String) async throws {
        let app = try InstalledApp(version: version("1.2.0"), url: installed.url, trust: .anySignedKalico)
        let work = try app.makeWorkFolder()
        defer { try? FileManager.default.removeItem(at: work) }
        let image = work.appending(path: "Kalicat.dmg")
        try await Published.version.value.image.write(to: image)

        try? await app.install(image, version: version(expected))

        #expect(try FileManager.default.contentsOfDirectory(atPath: work.appending(path: "Volume").path) == [])
    }

    @Test func aFolderThatCannotBeChangedFailsBeforeTheDownload() async throws {
        try await gitHub.publish("1.3.0", .reply(200, Published.version.value.image))
        let applications = installed.url.deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: applications)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: applications) }
        let model = try model()
        await model.ask()

        model.start()

        #expect(try await failure(model)?.step == .install)
        #expect(gitHub.requests == [FakeGitHub.latest])
    }
}
