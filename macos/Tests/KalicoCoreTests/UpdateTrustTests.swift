import Foundation
@testable import KalicoCore
import Testing

extension UpdateTrust {
    static let anySignedKalico = UpdateTrust(
        imageRequirement: "always", appRequirement: "identifier \"\(FakeApp.identifier)\"",
    )
}

struct UpdateTrustTests {
    private static let anotherTeam = "anchor apple generic and certificate leaf[subject.OU] = \"ABCDE12345\""

    private let folder: TemporaryFolder

    init() throws {
        folder = try TemporaryFolder()
    }

    private func app(_ version: String = "v1.3.0", identifier: String = FakeApp.identifier) async throws -> FakeApp {
        try await .make(version, identifier: identifier, at: folder.url.appending(path: "Kalicat.app"))
    }

    private func refusal(_ app: FakeApp, _ trust: UpdateTrust = .anySignedKalico) throws -> UpdateError {
        try #require(#expect(throws: UpdateError.self) {
            try trust.checkApp(app.url, version: version("1.3.0"))
        })
    }

    @Test func theSignedAppOfTheReleasePasses() async throws {
        try await UpdateTrust.anySignedKalico.checkApp(app().url, version: version("1.3.0"))
    }

    @Test func anAppOfAnotherTeamIsRefused() throws {
        let calculator = URL(filePath: "/System/Applications/Calculator.app")
        let apple = UpdateTrust(imageRequirement: "anchor apple", appRequirement: "anchor apple")
        let team = UpdateTrust(imageRequirement: Self.anotherTeam, appRequirement: Self.anotherTeam)

        try apple.checkImage(calculator)
        #expect(throws: UpdateError.self) { try team.checkImage(calculator) }
        #expect(try refusal(FakeApp(url: calculator), team).step == .trust)
    }

    @Test func anotherIdentifierIsRefused() async throws {
        #expect(try await refusal(app(identifier: "com.example.kalico")).step == .trust)
    }

    @Test(arguments: ["v1.2.0", "v1.3.1", "c43b233"])
    func anotherVersionIsRefused(_ found: String) async throws {
        let refusal = try await refusal(app(found))

        #expect(refusal == UpdateError(.trust, "O arquivo da versão 1.3.0 tem a versão \(found)."))
    }

    @Test func aFileChangedInsideTheAppIsRefused() async throws {
        let app = try await app()
        try write("changed", to: app.example)

        #expect(try refusal(app).step == .trust)
    }

    @Test func anEngineOfSomeoneElseIsRefused() async throws {
        let app = try await app()
        try FileManager.default.removeItem(at: app.engine)
        try FileManager.default.copyItem(at: URL(filePath: "/usr/bin/false"), to: app.engine)

        #expect(try refusal(app).step == .trust)
    }

    @Test func aRequirementThatCannotBeReadRefusesEverything() async throws {
        let unreadable = UpdateTrust(imageRequirement: "signed by us", appRequirement: "signed by us")

        #expect(try await refusal(app(), unreadable).step == .trust)
    }

    @Test func aBuildWithoutADeveloperIDDoesNotUpdateItself() async throws {
        let bundle = try #require(Bundle(url: await app("v1.2.0").url))

        #expect(InstalledApp(bundle) == nil)
    }
}
