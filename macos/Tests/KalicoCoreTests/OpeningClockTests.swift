@testable import KalicoCore
import Testing

struct OpeningClockTests {
    @Test func anAppThatIsReadyOpensInTwoAndAHalfSeconds() {
        let clock = OpeningClock(readyAt: 0.3)

        #expect(clock.filmTime(at: 1) == 1)
        #expect(clock.filmTime(at: 1.4) == OpeningClock.goodbye)
        #expect(!clock.isOver(at: 2.45))
        #expect(clock.isOver(at: 2.51))
    }

    @Test func theCatLooksAroundUntilTheAppIsReady() {
        let clock = OpeningClock(readyAt: nil)

        for second in stride(from: 1.4, to: 60, by: 0.25) {
            #expect((1.4 ... 3.4).contains(clock.filmTime(at: second)), "at \(second) s")
            #expect(!clock.isOver(at: second))
        }
    }

    @Test(arguments: [(1.6, 3.4), (3.3, 3.4), (3.5, 5.1), (5.0, 5.1), (6.0, 6.8)])
    func itFinishesTheLookItStartedBeforeItSaysGoodbye(_ readyAt: Double, _ end: Double) {
        let clock = OpeningClock(readyAt: readyAt)

        #expect(clock.filmTime(at: end - 0.01) < 3.4)
        #expect(abs(clock.filmTime(at: end + 0.1) - 3.5) < 0.0001)
        #expect(!clock.isOver(at: end + 1.2))
        #expect(clock.isOver(at: end + 1.31))
    }
}
