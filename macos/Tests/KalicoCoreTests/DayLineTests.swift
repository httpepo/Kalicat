import Foundation
@testable import KalicoCore
import Testing

struct DayLineTests {
    private let home = URL(filePath: anaHome, directoryHint: .isDirectory)

    private func line(_ changes: [String: Any], at now: String = "2026-12-13T15:36:00-03:00") throws -> DayLine {
        let status = try quietStatus(changes)
        return try DayLine(status, Health(status, home: home), phrasing(at: now))
    }

    private func day(_ applications: [(String, String)], searches: [String] = []) -> [String: Any] {
        [
            "starts_at": "2026-12-13T00:00:00-03:00",
            "applications": applications.map { hour, company in
                ["at": "2026-12-13T\(hour):00-03:00", "company": company, "title": "iOS Engineer"]
            },
            "searches": searches.map { ["at": "2026-12-13T\($0):00-03:00", "new_jobs": 3] },
        ]
    }

    @Test func everyApplicationAndSearchHasItsPlaceInTheDay() throws {
        let line = try line(["day": day(
            [("06:00", "Atlas Grocery"), ("14:24", "Vela Robotics")], searches: ["00:00", "12:00", "15:00"],
        )])

        #expect(line.now == 0.65)
        #expect(line.nowText == "agora, 15:36")
        #expect(line.marks.map(\.fraction) == [0.25, 0.6])
        #expect(line.marks.map(\.title) == ["Atlas Grocery", "Vela Robotics"])
        #expect(line.marks.map(\.detail) == ["Enviado às 06:00", "Enviado às 14:24"])
        #expect(line.marks.map(\.spoken) == ["Atlas Grocery, às 06:00", "Vela Robotics, às 14:24"])
        #expect(line.searches == [0, 0.5, 0.625])
        #expect(line.spoken == "Linha de hoje: 2 envios e 3 buscas até 15:36")
    }

    @Test func theCountsAgreeInNumber() throws {
        let one = try line(["day": day([("06:00", "Atlas Grocery")], searches: ["06:02"])])

        #expect(one.spoken == "Linha de hoje: 1 envio e 1 busca até 15:36")
    }

    @Test func theNextApplicationIsNotCountedAsSent() throws {
        let line = try line([
            "day": day([("14:24", "Vela Robotics")]), "next_application_at": "2026-12-13T18:00:00-03:00",
        ])

        #expect(line.marks.map(\.isNext) == [false, true])
        #expect(line.marks.last?.fraction == 0.75)
        #expect(line.marks.last?.title == "Próximo envio")
        #expect(line.marks.last?.detail == "Por volta de 18:00")
        #expect(line.marks.last?.spoken == "Próximo envio, por volta de 18:00")
        #expect(line.spoken == "Linha de hoje: 1 envio e 0 buscas até 15:36")
    }

    @Test(arguments: [
        ("2026-12-13T15:40:00-03:00", "running", true), ("2026-12-14T00:05:00-03:00", "running", false),
        ("2026-12-13T15:35:00-03:00", "running", false), ("2026-12-13T15:40:00-03:00", "off", false),
        ("2026-12-13T15:40:00-03:00", "failed", false),
    ])
    func theNextApplicationIsShownWhenItComesToday(_ next: String, _ state: String, _ isShown: Bool) throws {
        let line = try line([
            "next_application_at": next, "agents": [agent("collect", state), agent("apply", state)],
        ])

        #expect(line.marks.contains(where: \.isNext) == isShown)
    }

    @Test func aPauseHidesTheNextApplication() throws {
        let line = try line([
            "next_application_at": "2026-12-13T15:40:00-03:00", "paused_since": "2026-12-13T15:00:00-03:00",
        ])

        #expect(line.marks.isEmpty)
    }

    @Test func theDayStartsAgainAtMidnightEvenWithTheReportOfYesterday() throws {
        let line = try line(
            ["day": day([("15:08", "Vela Robotics")], searches: ["15:02"])], at: "2026-12-14T00:00:00-03:00",
        )

        #expect(line.now == 0)
        #expect(line.nowText == "agora, 00:00")
        #expect(line.marks.isEmpty)
        #expect(line.searches.isEmpty)
        #expect(line.spoken == "Linha de hoje: 0 envios e 0 buscas até 00:00")
    }

    @Test func aDayWithoutAReportOnlyHasTheCurrentTime() throws {
        let line = try DayLine(nil, nil, phrasing(at: "2026-12-13T15:36:00-03:00"))

        #expect(line.now == 0.65)
        #expect(line.marks.isEmpty)
        #expect(line.searches.isEmpty)
        #expect(line.spoken == "Linha de hoje até 15:36")
    }

    @Test func theHoursAreTheOnesOfTheEngine() throws {
        let status = try quietStatus(["timezone": "Asia/Tokyo", "day": [
            "starts_at": "2026-12-14T00:00:00+09:00",
            "applications": [["at": "2026-12-14T01:30:00+09:00", "company": "Vela Robotics", "title": "iOS Engineer"]],
            "searches": [],
        ]])
        let phrasing = try Phrasing(now: date("2026-12-13T18:00:00Z"), calendar: status.calendar)
        let line = DayLine(status, .running, phrasing)

        #expect(line.nowText == "agora, 03:00")
        #expect(line.now == 0.125)
        #expect(line.marks.map(\.detail) == ["Enviado às 01:30"])
    }

    @Test func anEngineWithoutATimeZoneUsesTheOneOfTheMac() throws {
        #expect(try quietStatus(["timezone": "Local"]).calendar.timeZone == .current)
    }

    @Test func aDayThatLosesAnHourKeepsTheHoursInPlace() throws {
        let status = try quietStatus(["timezone": "America/New_York"])
        let noon = try Phrasing(now: date("2026-03-08T12:00:00-04:00"), calendar: status.calendar)

        #expect(DayLine(status, .running, noon).now == 0.5)
    }

    @Test func thePointerFindsTheNearestMark() throws {
        let line = try line(["day": day([("12:00", "Atlas Grocery"), ("12:12", "Vela Robotics")])])

        #expect(line.mark(near: 0.503, within: 0.01)?.title == "Atlas Grocery")
        #expect(line.mark(near: 0.505, within: 0.01)?.title == "Vela Robotics")
        #expect(line.mark(near: 0.52, within: 0.01) == nil)
    }
}

struct DayPlacementTests {
    private static let minutes = (0..<1440).map { Double($0) / 1440 }
    private static let hours = stride(from: 0.0, through: 24, by: 3).map { $0 / 24 }

    private func shownHours(at now: Double, in width: CGFloat) -> [Double] {
        Self.hours.filter { hour in
            DayPlacement.hasRoom(
                .init(fraction: hour, length: 20), beside: .init(fraction: now, length: 71), in: width, gap: 8,
            )
        }
    }

    private func span(_ label: DayPlacement.Label, in width: CGFloat) -> ClosedRange<CGFloat> {
        let start = DayPlacement.start(of: label, in: width)
        return start...(start + label.length)
    }

    @Test(arguments: [480, 544, 924, 1084] as [CGFloat])
    func theHoursNeverTouchTheCurrentTime(_ width: CGFloat) {
        for now in Self.minutes {
            let taken = span(.init(fraction: now, length: 71), in: width)
            #expect(taken.lowerBound >= 0 && taken.upperBound <= width)
            for hour in shownHours(at: now, in: width) {
                let label = span(.init(fraction: hour, length: 20), in: width)
                #expect(label.lowerBound >= 0 && label.upperBound <= width)
                #expect(!label.overlaps(taken))
            }
        }
    }

    @Test func onlyTheHourUnderTheCurrentTimeIsHidden() {
        #expect(shownHours(at: 0.65, in: 1084) == Self.hours.filter { $0 != 0.625 })
        #expect(shownHours(at: 0.5625, in: 1084) == Self.hours)
        #expect(shownHours(at: 0, in: 1084) == Array(Self.hours.dropFirst()))
        #expect(shownHours(at: 0.999, in: 1084) == Array(Self.hours.dropLast()))
    }

    private static let cat = CGSize(width: 270, height: 236)

    private func seat(at now: Double, page width: CGFloat, clearOf texts: [CGRect]) -> CGRect {
        DayPlacement.seat(
            Self.cat, around: 92 + (width - 116) * now, in: 24...(width - 24), floor: 312, clearOf: texts, gap: 12,
        )
    }

    private func texts(page width: CGFloat, scale: CGFloat) -> [CGRect] {
        [
            CGRect(x: 24, y: 10, width: 433 * scale, height: 74 * scale),
            CGRect(x: 24, y: 10 + 94 * scale, width: 230 * scale, height: 40 * scale),
            CGRect(x: width - 24 - 107 * scale, y: 10, width: 107 * scale, height: 72 * scale),
        ]
    }

    @Test(arguments: [600, 660, 1040, 1200] as [CGFloat], [1, 1.5] as [CGFloat])
    func theCatStaysInThePageAndClearOfTheTextAllDay(_ width: CGFloat, _ scale: CGFloat) {
        let texts = texts(page: width, scale: scale)
        for now in Self.minutes {
            let cat = seat(at: now, page: width, clearOf: texts)
            #expect(cat.minX >= 24 && cat.maxX <= width - 24)
            #expect(!texts.contains { $0.intersects(cat) })
        }
    }

    @Test func theCatSitsOnTheCurrentTimeWhenNothingIsInTheWay() {
        let cat = seat(at: 0.75, page: 1200, clearOf: texts(page: 1200, scale: 1))

        #expect(cat.midX == 92 + 1084 * 0.75)
        #expect(cat.maxY == 312)
    }

    @Test func aTextInTheWayPushesTheCatDown() {
        let texts = texts(page: 1200, scale: 1)

        #expect(seat(at: 0, page: 1200, clearOf: texts).minY == texts[1].maxY + 12)
        #expect(seat(at: 0.4, page: 1200, clearOf: texts).minY == texts[0].maxY + 12)
    }
}
