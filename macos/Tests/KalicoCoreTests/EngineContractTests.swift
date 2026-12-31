import Foundation
@testable import KalicoCore
import Testing

struct EngineContractTests {
    @Test func decodesTheSettings() throws {
        let settings = try EngineSettings.decode(Golden.data("settings"))
        let chrome = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

        #expect(settings.application == .init(
            maxPerDay: 20, minIntervalMinutes: 20, maxIntervalMinutes: 40, companyCooldownDays: 120, keepAwake: true,
        ))
        #expect(settings.alerts == .init(macNotification: true, email: true))
        #expect(settings.model == .init(
            baseUrl: "http://127.0.0.1:9", chatModel: "gemma-4-12B-it-oQ4e-mtp", timeoutSeconds: 300, rerankerUrl: "",
            hasKey: true,
        ))
        #expect(settings.browser == .init(chromePath: chrome, found: chrome))
        #expect(settings.mail == .init(address: "ana.vagas@example.org", isConfigured: true, hasPassword: true))
    }

    @Test(arguments: [
        SettingChange.applicationsPerDay(30), .minutesBetweenApplications(20 ... 40), .companyCooldownDays(120),
        .keepsTheMacAwake(false), .macAlerts(false), .emailAlerts(false), .modelAddress("http://127.0.0.1:8000"),
        .model("other"), .answerTimeout(seconds: 60), .rerankerAddress(""), .chrome(path: ""),
    ])
    func changesOnlySettingsThatTheEngineHas(_ change: SettingChange) throws {
        let shown = try #require(JSONSerialization.jsonObject(with: Golden.data("settings")) as? [String: Any])

        for pair in change.pairs {
            let path = pair.prefix { $0 != "=" }.split(separator: ".").map(String.init)
            let section = try #require(shown[path[0]] as? [String: Any])
            #expect(section[path[1]] != nil, "\(pair)")
        }
    }
    @Test func decodesTheModels() throws {
        let list = try ModelList.decode(Golden.data("models"))

        #expect(list.state == .ready)
        #expect(list.detail.isEmpty)
        #expect(list.current == "Qwen3-14B-4bit")
        #expect(list.recommended == "gemma-4-12B-it-oQ4e-mtp")
        #expect(list.models == ["gemma-4-12B-it-oQ4e-mtp", "Qwen3-14B-4bit", "gemma-3-12b-it-4bit"])
        #expect(list.hasCurrent)
    }
    @Test func decodesTheMailbox() throws {
        let account = try MailAccount.decode(Golden.data("mail"))

        #expect(account.address == "ana.vagas@gmail.com")
        #expect(account.imapHost == "imap.gmail.com")
        #expect(account.smtpHost == "smtp.gmail.com")
    }
    @Test func decodesTheRulesAndSendsThemBack() throws {
        let golden = try Golden.data("rules")
        let rules = try SearchRules.decode(golden)

        #expect(rules.terms == ["Swift", "iOS", "SwiftUI", "UIKit", "macOS", "watchOS"])
        #expect(rules.places.map(\.name) == [
            "Brazil", "Worldwide", "Europe", "United States", "Portugal", "Recife", "Curitiba", "San Francisco",
        ])
        #expect(rules.places.filter { !$0.isOn }.map(\.id) == ["remote:Europe", "onsite:Recife"])
        #expect(rules.places.filter { $0.kind == .onsite }.map(\.name) == ["Recife", "Curitiba", "San Francisco"])
        #expect(rules.monthlySalary.map(\.currency) == ["BRL", "USD", "EUR"])
        #expect(rules.monthlySalary.map(\.amount) == [13000, 6000, 6000])

        var sent = try #require(JSONSerialization.jsonObject(with: EngineJSON.encode(rules)) as? [String: Any])
        sent["schema"] = 1
        #expect(try sent as NSDictionary == JSONSerialization.jsonObject(with: golden) as? NSDictionary)
    }
    @Test func decodesTheDetailsOfAJob() throws {
        let job = try JobDetails.decode(Golden.data("job"))

        #expect(job.id == 1)
        #expect(job.workplace == .remote)
        #expect(job.locations == ["Remote", "Americas"])
        #expect(job.salary == .init(
            text: "US$ 130,000 - US$ 160,000 per year", currency: "USD", min: 130_000, max: 160_000, period: .year,
        ))
        #expect(job.description.components(separatedBy: "\n\n") == [
            "You will own payments in our iOS app, from the cart to the receipt.",
            "What we expect",
            "- Solid Swift & SwiftUI\n- Some StoreKit, and XCTest\n- Three years with Kotlin",
            "We work remotely across the Americas.",
        ])
        #expect(job.skills == .init(
            matched: ["SwiftUI", "Swift", "Automated tests", "In-app purchases"], missing: ["Kotlin", "GraphQL"],
        ))
        #expect(job.summary == "Strong Swift and payments, no Kotlin.")
    }
}
