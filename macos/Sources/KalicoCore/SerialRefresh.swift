@MainActor
public final class SerialRefresh {
    private var latest: Task<Void, Never>?
    private var isWaiting = false

    public init() {}

    public func run(_ work: @escaping @MainActor () async -> Void) async {
        if !isWaiting {
            isWaiting = true
            let previous = latest
            latest = Task {
                await previous?.value
                isWaiting = false
                await work()
            }
        }
        await latest?.value
    }

    public func waitUntilIdle() async {
        await latest?.value
    }
}
