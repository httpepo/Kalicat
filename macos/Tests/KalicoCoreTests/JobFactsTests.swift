import Foundation
@testable import KalicoCore
import Testing

struct JobFactsTests {
    private func found(_ changes: [String: Any]) throws -> FoundJob {
        try #require(JobsReport.decode(jobsData([foundJob(1, "Vela Robotics", changes)])).jobs.first)
    }

    private func place(_ location: String, _ details: JobDetails? = nil) throws -> String {
        try found(["locations": location.isEmpty ? [] : [location]]).place(details, phrasing())
    }

    @Test(arguments: [
        ("Remote", "Remoto"), ("Remote, US", "Remoto (EUA)"), ("Remote - Europe", "Remoto (Europa)"),
        ("Remote (Germany)", "Remoto (Alemanha)"), ("US (Remote)", "Remoto (EUA)"),
        ("Remoto, Brasil", "Remoto (Brasil)"), ("Remote, LATAM", "Remoto (América Latina)"),
        ("Remote - Anywhere", "Remoto (mundo todo)"), ("FULLY REMOTE, Canada", "Remoto (Canadá)"),
        ("Remoto, Estados Unidos", "Remoto (EUA)"),
        ("Berlin", "Berlin"), ("São Paulo, Brazil", "São Paulo, Brasil"), ("San Francisco, CA", "San Francisco, CA"),
        ("", ""),
    ])
    func thePlaceOfTheListIsInPortuguese(_ location: String, _ expected: String) throws {
        #expect(try place(location) == expected)
    }

    @Test func theDetailsSayHowTheJobIsDone() throws {
        #expect(try place("Berlin", jobDetails(["workplace": "remote", "locations": ["Berlin"]])) == "Remoto (Berlin)")
        #expect(try place("Berlin", jobDetails(["workplace": "hybrid", "locations": ["Berlin", "Munich"]]))
            == "Híbrido em Berlin e Munich")
        #expect(try place("Berlin", jobDetails(["workplace": "onsite", "locations": ["Berlin", "Berlin"]]))
            == "Presencial em Berlin")
        #expect(try place("", jobDetails(["workplace": "remote"])) == "Remoto")
        #expect(try place("", jobDetails(["workplace": "hybrid"])) == "Híbrido")
        #expect(try place("Remote", jobDetails(["locations": ["Remote", "Remote, Canada"]])) == "Remoto (Canadá)")
    }

    @Test func theListSaysItUntilTheDetailsAreRead() throws {
        let job = try found(["workplace": "hybrid", "locations": ["Berlin", "Zurich, Switzerland"]])

        #expect(try job.place(nil, phrasing()) == "Híbrido em Berlin e Zurich, Suíça")
        #expect(try job.place(jobDetails(), phrasing()) == "Híbrido em Berlin e Zurich, Suíça")
        #expect(try job.place(jobDetails(["workplace": "onsite", "locations": ["Lisbon"]]), phrasing())
            == "Presencial em Lisbon")
    }

    @Test func aLongListOfPlacesIsCut() throws {
        let cities = ["Berlin", "Munich", "Lisbon", "Madrid", "Paris", "Rome"]

        #expect(try place("", jobDetails(["workplace": "onsite", "locations": cities]))
            == "Presencial em Berlin, Munich, Lisbon, Madrid e mais 2")
    }

    @Test(arguments: [
        ("USD", 130_000, 160_000, "year", "US$ 130 mil a 160 mil por ano"),
        ("BRL", 14_500, 18_000, "month", "R$ 14,5 mil a 18 mil por mês"),
        ("BRL", 0, 7000, "month", "Até R$ 7 mil por mês"),
        ("EUR", 85_000, 0, "year", "A partir de € 85 mil por ano"),
        ("GBP", 90_000, 90_000, "year", "£ 90 mil por ano"),
        ("USD", 45, 62.5, "hour", "US$ 45 a 62,5 por hora"),
        ("USD", 1_200_000, 0, "year", "A partir de US$ 1,2 mi por ano"),
        ("CHF", 137_250, 0, "", "A partir de CHF 137,25 mil"),
    ] as [(String, Double, Double, String, String)])
    func aSalaryIsWrittenAsPeopleSayIt(
        _ currency: String, _ min: Double, _ max: Double, _ period: String, _ expected: String,
    ) throws {
        let details = try jobDetails(["salary": [
            "text": "as posted", "currency": currency, "min": min, "max": max, "period": period,
        ]])

        #expect(try phrasing().salary(#require(details.salary)).replacing("\u{A0}", with: " ") == expected)
    }

    @Test func aSalaryThatWasNotReadIsShownAsPosted() throws {
        let details = try jobDetails(["salary": [
            "text": "Competitive, plus equity", "currency": "", "min": 0, "max": 0, "period": "",
        ]])

        #expect(try phrasing().salary(#require(details.salary)) == "Competitive, plus equity")
    }

    @Test func thePostingSaysWhenAndWhere() throws {
        let job = try found(["posted_at": "2026-12-13T10:00:00Z", "source": "hackernews"])

        #expect(try job.posted(phrasing(at: "2026-12-13T18:00:00Z")) == "Publicada há 8 h no Hacker News")
    }
}
