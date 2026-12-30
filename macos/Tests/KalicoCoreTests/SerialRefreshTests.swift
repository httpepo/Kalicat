@testable import KalicoCore
import Testing

@MainActor
private final class Screen {
    var stored = "before"
    private(set) var shown = ""
    private(set) var loads = 0
    private(set) var mostLoadsAtOnce = 0
    private var active = 0

    func load() async {
        active += 1
        loads += 1
        mostLoadsAtOnce = max(mostLoadsAtOnce, active)
        let read = stored
        try? await Task.sleep(for: .milliseconds(100))
        shown = read
        active -= 1
    }
}

@MainActor
struct SerialRefreshTests {
    private let refresh = SerialRefresh()
    private let screen = Screen()

    private func request() -> Task<Void, Never> {
        Task { await refresh.run(screen.load) }
    }

    @Test func runsNeverOverlapAndWaitingRequestsShareOneRun() async throws {
        let first = request()
        try await Task.sleep(for: .milliseconds(30))
        let waiting = [request(), request(), request()]
        await first.value
        for task in waiting {
            await task.value
        }

        #expect(screen.mostLoadsAtOnce == 1)
        #expect(screen.loads == 2)
    }

    @Test func aRequestDuringARunSeesWhatChangedAfterItStarted() async throws {
        let timer = request()
        try await Task.sleep(for: .milliseconds(30))
        screen.stored = "after"
        await request().value

        #expect(screen.shown == "after")
        await timer.value
    }

    @Test func idleMeansThatNothingIsLeftToRun() async throws {
        _ = request()
        try await Task.sleep(for: .milliseconds(30))
        _ = request()
        await Task.yield()
        await refresh.waitUntilIdle()

        #expect(screen.loads == 2)
    }
}
