import Foundation
@testable import KalicoCore
import Testing

func version(_ text: String) throws -> AppVersion {
    try #require(AppVersion(text))
}

struct AppVersionTests {
    @Test func aTagIsAVersion() throws {
        #expect(try version("v1.2.0") == version("1.2.0"))
        #expect(try version("v1.2.0").description == "1.2.0")
    }

    @Test(arguments: ["c43b233", "v1.2.0-3-gabc1234", "v1.2.0-beta", "v1.2", "1.2.0.1", "vv1.2.0", "0", ""])
    func anyOtherBuildIsNot(_ text: String) {
        #expect(AppVersion(text) == nil)
    }

    @Test func versionsAreComparedNumberByNumber() throws {
        let sorted = try ["v0.9.9", "v1.2.0", "v1.2.1", "v1.10.0", "v2.0.0"].map(version)

        #expect(sorted.reversed().sorted() == sorted)
        #expect(try !(version("v1.2.0") < version("1.2.0")))
    }
}

struct ReleasesTests {
    private let gitHub: FakeGitHub

    init() async throws {
        gitHub = try await FakeGitHub()
    }

    private func reply(_ json: String, _ status: Int = 200) {
        gitHub.answer(FakeGitHub.latest, .reply(status, Data(json.utf8)))
    }

    @Test func theLatestReleaseIsItsTag() async throws {
        try gitHub.publish("1.3.0")

        #expect(try await gitHub.releases.latest() == version("1.3.0"))
    }

    @Test func aRepositoryWithoutReleasesHasNone() async throws {
        reply(#"{"message": "Not Found", "status": "404"}"#, 404)

        #expect(try await gitHub.releases.latest() == nil)
    }

    @Test(arguments: [
        #"{"tag_name": "v1.3.0", "assets": []}"#,
        #"{"tag_name": "v1.3.0", "assets": [{"name": "Kalicat-1.2.0.dmg"}]}"#,
        #"{"tag_name": "nightly", "assets": [{"name": "Kalicat-nightly.dmg"}]}"#,
        #"{"tag_name": "1.3.0", "assets": [{"name": "Kalicat-1.3.0.dmg"}]}"#,
    ])
    func aReleaseThatCannotBeDownloadedDoesNotCount(_ release: String) async throws {
        reply(release)

        #expect(try await gitHub.releases.latest() == nil)
    }

    @Test func aRefusalIsNotAMissingRelease() async throws {
        reply(#"{"message": "API rate limit exceeded"}"#, 403)

        await #expect(throws: UpdateError(.check, "HTTP 403")) {
            try await gitHub.releases.latest()
        }
    }

    @Test func anAnswerThatIsNotAReleaseIsAnError() async throws {
        reply("<html>Sign in to the network</html>")

        let error = await #expect(throws: UpdateError.self) { try await gitHub.releases.latest() }
        #expect(error?.step == .check)
    }

    @Test func noNetworkIsAnError() async throws {
        let releases = gitHub.releases
        gitHub.stop()

        let error = await #expect(throws: UpdateError.self) { try await releases.latest() }
        #expect(error?.step == .check)
    }
}

struct UpdateItemTests {
    private func update(_ step: Update.Step = .available) throws -> Update {
        try Update(version: version("1.3.0"), step: step)
    }

    @Test func anUpdateIsBelowEveryProblemAndDecision() throws {
        let status = try quietStatus([
            "failed": [failedJob("Kite Freight", afterSubmit: false)],
            "review": [job("Vela Robotics")],
            "missing_skills": [["name": "GraphQL", "jobs": 3]],
        ])
        let checks = [SetupCheck(subject: .model, state: .problem, detail: "oMLX: connection refused")]
        let items = try Attention.items(
            setup: .success(checks), status: status, update: update(), phrasing: phrasing(),
        )

        #expect(items.map(\.id) == [.check(.model), .failedApplications, .review, .update, .missingSkills])
    }

    @Test func aFailedUpdateStaysInItsPlace() throws {
        let status = try quietStatus([
            "review": [job("Vela Robotics")], "missing_skills": [["name": "GraphQL", "jobs": 3]],
        ])
        let failed = try update(.failed(UpdateError(.trust, "invalid signature")))
        let items = try Attention.items(setup: nil, status: status, update: failed, phrasing: phrasing())

        #expect(items.map(\.id) == [.review, .update, .missingSkills])
        #expect(items.map(\.severity) == [.decision, .problem, .note])
    }

    @Test func anUpdateIsShownWhenNothingElseIs() throws {
        let items = try Attention.items(setup: nil, status: nil, update: update(), phrasing: phrasing())

        #expect(items.map(\.title) == ["Kalicat 1.3.0 está disponível"])
    }

    @Test func theItemSaysWhatHappens() throws {
        let failure = UpdateError(.download, "The network connection was lost.")
        let failed = try Attention(update(.failed(failure)))

        #expect(try Attention(update(.downloading(fraction: 0.421))).title == "Baixando o Kalicat 1.3.0")
        #expect(try Attention(update(.downloading(fraction: 0.421))).detail.hasPrefix("42"))
        #expect(try Attention(update(.installing)).title == "Instalando o Kalicat 1.3.0")
        #expect(try Attention(update(.installed)).title == "Kalicat 1.3.0 está instalado")
        #expect(failed.title == "Não foi possível instalar o Kalicat 1.3.0")
        #expect(failed.detail == "O download não terminou. Confira sua conexão e tente de novo.")
        #expect(failed.engineMessage == "The network connection was lost.")
    }

    @Test func withHomebrewTheItemGivesTheCommand() throws {
        let item = try Attention(Update(version: version("1.3.0"), channel: .homebrew))

        #expect(item.detail == "Rode brew upgrade --cask kalicat no Terminal. Depois, abra o Kalicat de novo.")
    }
}

struct UpdateSummaryTests {
    private func summary(_ update: Update?, _ latest: UpdateAnswer? = nil) -> UpdateSummary {
        UpdateSummary(update: update, latest: latest, version: "1.2.0")
    }

    @Test func theNewVersionComesWithTheOneYouHave() throws {
        #expect(try summary(Update(version: version("1.3.0"))) == UpdateSummary(
            title: "Kalicat 1.3.0 está disponível", detail: "Você tem a versão 1.2.0.",
        ))

        let downloading = try Update(version: version("1.3.0"), step: .downloading(fraction: 0.421))
        #expect(summary(downloading).detail.hasPrefix("42"))
    }

    @Test func aFailureSaysWhyInTheWordsOfTheAppAndOfTheSystem() throws {
        let check = UpdateError(.check, "HTTP 403")
        let trust = UpdateError(.trust, "invalid signature")

        #expect(summary(nil, .failed(check)) == UpdateSummary(
            title: "Não foi possível procurar atualizações",
            detail: "O GitHub não informou a versão mais nova. Confira sua conexão e tente de novo.",
            reason: "HTTP 403",
        ))
        #expect(try summary(Update(version: version("1.3.0"), step: .failed(trust))) == UpdateSummary(
            title: "Não foi possível instalar o Kalicat 1.3.0",
            detail: "O arquivo baixado não é a versão assinada por quem fez este app. Nada foi instalado.",
            reason: "invalid signature",
        ))
    }

    @Test func withoutANewVersionTheLastLookIsTheAnswer() throws {
        #expect(try summary(nil, .upToDate(version("1.2.0"))).detail == "Você tem a versão 1.2.0, a mais nova.")
        #expect(summary(nil) == UpdateSummary(
            title: "Kalicat 1.2.0", detail: "Procure para saber se há uma versão mais nova.",
        ))
    }
}

struct HomebrewTests {
    @Test func onlyTheFolderOfTheCaskSaysThatTheAppCameFromHomebrew() throws {
        let (one, other) = try (TemporaryFolder(), TemporaryFolder())
        try write("", to: one.url.appending(path: "Caskroom/another/1.0/app"))
        #expect(!Homebrew.hasKalicat(in: [one.url, other.url]))

        try write("", to: other.url.appending(path: "Caskroom/kalicat/1.3.0/app"))
        #expect(Homebrew.hasKalicat(in: [one.url, other.url]))
    }
}
