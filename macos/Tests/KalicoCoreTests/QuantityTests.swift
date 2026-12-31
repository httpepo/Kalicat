import Foundation
@testable import KalicoCore
import Testing

struct QuantityTests {
    private func application(
        perDay: Int = 20, _ interval: (Int, Int) = (20, 40), cooldown: Int = 120,
    ) throws -> EngineSettings.Application {
        let text = """
        {"schema":1,"application":{"max_per_day":\(perDay),"min_interval_minutes":\(interval.0),\
        "max_interval_minutes":\(interval.1),"company_cooldown_days":\(cooldown),"keep_awake":true},\
        "alerts":{"mac_notification":true,"email":true},\
        "llm":{"base_url":"","chat_model":"","timeout_seconds":300,"reranker_url":"","has_key":true},\
        "browser":{"chrome_path":"","found":""},"mail":{"address":"","is_configured":true,"has_password":true}}
        """
        return try EngineSettings.decode(Data(text.utf8)).application
    }

    @Test(arguments: [
        (20, 15, 25), (22, 20, 25), (24, 20, 25), (5, nil, 10), (40, 35, 45), (120, 115, nil), (119, 115, 120),
        (3, nil, 5), (200, 195, nil),
    ] as [(Int, Int?, Int?)])
    func aStepGoesToTheNextRoundNumber(_ value: Int, _ lower: Int?, _ higher: Int?) {
        let quantity = Quantity(value, in: 5 ... 120, by: 5)

        #expect(quantity.lower == lower)
        #expect(quantity.higher == higher)
    }

    @Test func theEndsOfTheIntervalNeverCross() throws {
        for (shortest, longest) in [(20, 40), (38, 39), (40, 40), (1, 3), (5, 5), (130, 200)] {
            let application = try application((shortest, longest))
            for step in [application.minInterval.lower, application.minInterval.higher] {
                #expect(step.map { $0 <= longest } ?? true)
            }
            for step in [application.maxInterval.lower, application.maxInterval.higher] {
                #expect(step.map { $0 >= shortest } ?? true)
            }
        }
        #expect(try application((40, 40)).minInterval.higher == nil)
        #expect(try application((40, 40)).maxInterval.lower == nil)
    }

    @Test func theWaitForACompanyIsNeverUnderNinetyDays() throws {
        #expect(try application(cooldown: 100).cooldown.lower == 90)
        #expect(try application(cooldown: 95).cooldown.lower == 90)
        #expect(try application(cooldown: 90).cooldown.lower == nil)
        #expect(try application(cooldown: 180).cooldown.higher == nil)
    }

    @Test func aNumberWrittenInTheFileAboveTheLimitOnlyGoesDown() throws {
        #expect(try application(perDay: 60).perDay.lower == 59)
        #expect(try application(perDay: 60).perDay.higher == nil)
        #expect(try application(perDay: 1).perDay.lower == nil)
    }
}
