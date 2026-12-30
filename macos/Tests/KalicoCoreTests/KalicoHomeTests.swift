import Foundation
@testable import KalicoCore
import Testing

struct KalicoHomeTests {
    private let folder: TemporaryFolder
    private let home: KalicoHome

    init() throws {
        folder = try TemporaryFolder()
        home = KalicoHome(folder: folder.url)
        for name in ["config", "data/logs"] {
            try FileManager.default.createDirectory(
                at: folder.url.appending(path: name), withIntermediateDirectories: true,
            )
        }
    }

    @Test func theHomeIsInApplicationSupportUnlessTheEnvironmentNamesAnother() {
        #expect(KalicoHome(environment: [:]).folder.path.hasSuffix("/Library/Application Support/Kalico"))
        #expect(KalicoHome(environment: ["KALICO_HOME": "/tmp/kalico-test"]).folder.path == "/tmp/kalico-test")
    }

    @Test func aHomeIsReadyWhenItHasAResume() throws {
        try write("name: Ana", to: home.folder.appending(path: "config/master_cv.example.yaml"))
        #expect(!home.hasResume)

        try write("name: Ana", to: home.url(of: .masterCV))
        #expect(home.hasResume)
    }

    @Test func theProjectInDeveloperComesFirst() throws {
        let user = folder.url
        #expect(KalicoHome.existingProject(in: user) == nil)

        try write("name: Ana", to: user.appending(path: "kalico/config/master_cv.yaml"))
        #expect(KalicoHome.existingProject(in: user)?.path == user.appending(path: "kalico").path)

        try write("name: Ana", to: user.appending(path: "Developer/kalico/config/master_cv.yaml"))
        #expect(KalicoHome.existingProject(in: user)?.path == user.appending(path: "Developer/kalico").path)
    }

    @Test func aStampChangesWithItsOwnFilesOnly() throws {
        try write("db", to: home.folder.appending(path: "data/jobs.db"))
        try write("name: Ana", to: home.url(of: .masterCV))
        let (database, config) = (home.databaseStamp, home.configStamp)

        try write("frames", to: home.folder.appending(path: "data/jobs.db-wal"))
        #expect(home.databaseStamp != database)
        #expect(home.configStamp == config)

        try write("name: Ana Souza", to: home.url(of: .masterCV))
        #expect(home.configStamp != config)
    }

    @Test func openingTheDatabaseToReadIsNotAChange() throws {
        try write("db", to: home.folder.appending(path: "data/jobs.db"))
        let closed = home.databaseStamp

        try write("", to: home.folder.appending(path: "data/jobs.db-wal"))
        #expect(home.databaseStamp == closed)
    }

    @Test(arguments: ["data/jobs.db-wal", "data/jobs.db"])
    func aWriteToTheDatabaseIsNoticed(_ file: String) async throws {
        #expect(try await isNoticed(home.databaseChanges(latency: 0.1), writing: file, within: .seconds(10)))
    }

    @Test func anEditedConfigFileIsNoticed() async throws {
        #expect(try await isNoticed(
            home.configChanges(latency: 0.1), writing: "config/qa_memory.yaml", within: .seconds(10),
        ))
    }

    @Test(arguments: [("config/master_cv.yaml", true, 10), ("config/qa_memory.yaml", false, 2)])
    func onlyItsOwnFileIsAChangeOfTheResume(_ file: String, _ isChange: Bool, _ seconds: Int) async throws {
        let changes = home.resumeChanges(latency: 0.1)
        #expect(try await isNoticed(changes, writing: file, within: .seconds(seconds)) == isChange)
    }

    @Test func otherFilesAreNotNoticed() async throws {
        #expect(try await !isNoticed(
            home.databaseChanges(latency: 0.1), writing: "data/logs/apply.log", within: .seconds(2),
        ))
        #expect(try await !isNoticed(
            home.configChanges(latency: 0.1), writing: "data/jobs.db", within: .seconds(2),
        ))
    }

    private func isNoticed(
        _ changes: AsyncStream<Void>, writing file: String, within limit: Duration,
    ) async throws -> Bool {
        try await Task.sleep(for: .milliseconds(300))
        try write("changed", to: home.folder.appending(path: file))
        return await withTaskGroup(of: Bool.self) { group in
            group.addTask {
                for await _ in changes {
                    return true
                }
                return false
            }
            group.addTask {
                try? await Task.sleep(for: limit)
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
    }
}
