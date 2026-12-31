import Foundation
@testable import KalicoCore
import Testing

struct EngineStatusTests {
    @Test func decodesTheReportOfTheEngine() throws {
        let status = try Golden.status()

        #expect(try status.generatedAt == date("2026-12-13T18:00:00Z"))
        #expect(status.timezone == "America/Sao_Paulo")
        #expect(status.agents == [
            .init(name: .collect, state: .running, home: anaHome, otherProgram: formerEngine, error: nil),
            .init(
                name: .apply, state: .failed, home: anaHome, otherProgram: formerEngine,
                error: "Error: qa_memory.yaml: answers[0] has no patterns",
            ),
        ])
        #expect(try status.cycle == .init(
            startedAt: date("2026-12-13T17:40:00Z"), finishedAt: date("2026-12-13T17:46:00Z"),
            nextAt: date("2026-12-13T18:40:00Z"), error: "",
        ))
        #expect(!status.isPaused)
        #expect(try status.nextApplicationAt == date("2026-12-13T18:20:00Z"))
        #expect(status.quota == .init(day: "2026-12-13", submitted: 1, maxPerDay: 20))
        #expect(status.counts.first == .init(status: "QUEUED", count: 3))
        #expect(status.queue.map(\.company) == ["Acme", "Beta", "Gamma"])
        #expect(status.review.map(\.status) == ["GAP_PARTIAL", "REVIEW_GEO"])
        #expect(status.failed.map(\.job.company) == ["Omicron", "Zeta"])
        #expect(status.failed.map(\.afterSubmit) == [false, true])
        #expect(status.failed.map(\.screenshot) == [nil, "data/logs/failed-job7-20261213-091000.png"])
        #expect(status.applications.map(\.jobId) == [10, 8, 7, 9])
        #expect(status.applications.map(\.resumePath).first == .some(nil))
        #expect(try status.sources.contains(.init(
            source: "himalayas", startedAt: date("2026-12-13T15:00:00Z"), fetched: 0, inserted: 0,
            error: "HTTP 429 Too Many Requests",
        )))
        #expect(try status.breakers.compactMap(\.retryAt) == [date("2026-12-14T16:00:00Z")])
        #expect(status.boards == ["greenhouse": 2, "lever": 1])
        #expect(status.visaSponsors == 2)
        #expect(status.missingSkills == [.init(name: "GraphQL", jobs: 3), .init(name: "Fastlane", jobs: 2)])
        #expect(try status.replies == [.init(
            applicationId: 1, company: "Theta", title: "Senior iOS Engineer", kind: .interview,
            receivedAt: date("2026-12-13T16:20:00Z"),
        )])
    }

    @Test func decodesEveryKindOfActivity() throws {
        let activity = try Golden.status().activity
        let events = activity.map(\.event)

        #expect(try activity.first?.at == date("2026-12-13T17:41:00Z"))
        #expect(events.contains(.newJobs(count: 9, sources: ["ashby", "greenhouse"])))
        #expect(events.contains(.submitted(.init(jobId: 8, company: "Eta", title: "iOS Engineer", detail: nil))))
        #expect(events.contains(.confirmed(.init(
            jobId: 9, company: "Theta", title: "Senior iOS Engineer", detail: nil,
        ))))
        #expect(events.contains(.failed(.init(
            jobId: 7, company: "Zeta", title: "Senior iOS Engineer",
            detail: "unconfirmed after submit: no confirmation after submit",
        ))))
        #expect(events.contains(.review(.init(
            jobId: 4, company: "Delta", title: "Senior iOS Developer",
            detail: "location: hybrid in Lisbon, relocation not stated",
        ))))
        #expect(events.contains(.replied(.rejection, .init(
            jobId: 8, company: "Eta", title: "iOS Engineer", detail: "rejection",
        ))))
    }

    @Test func aCycleInProgressHasOnlyItsStart() throws {
        let status = try quietStatus(["cycle": ["started_at": "2026-12-13T14:40:00-03:00"]])

        #expect(status.cycle?.finishedAt == nil)
    }

    @Test func aMissingFieldIsReported() throws {
        var object = try #require(JSONSerialization.jsonObject(with: Golden.data("status")) as? [String: Any])
        object["quota"] = nil
        let data = try JSONSerialization.data(withJSONObject: object)

        #expect {
            try EngineStatus.decode(data)
        } throws: { error in
            if case .badJSON = error as? EngineError { true } else { false }
        }
    }

    @Test func anotherSchemaIsReportedBeforeItsFieldsAreRead() {
        #expect(throws: EngineError.unknownSchema(2)) {
            try EngineStatus.decode(Data(#"{"schema": 2, "jobs": []}"#.utf8))
        }
    }
}

struct SetupCheckTests {
    @Test func decodesTheChecksOfTheEngine() throws {
        let checks = try SetupCheck.decode(Golden.data("onboard"))

        #expect(checks.first == .init(
            subject: .masterCV, state: .info, detail: "created config/master_cv.yaml from the example — edit it",
        ))
        #expect(checks.filter { $0.state == .problem }.map(\.subject) == [
            .masterCV, .qaMemory, .visa, .pdftotext, .model, .mailbox,
        ])
    }

    @Test func theGoldenFileCoversEverySubject() throws {
        let checks = try SetupCheck.decode(Golden.data("onboard"))

        #expect(Set(checks.map(\.subject)) == Set(SetupCheck.Subject.allCases))
    }
}
