import Foundation

extension EngineClient {
    private static let longestRequeue = Duration.seconds(600)

    public func jobs() async throws(EngineError) -> JobsReport {
        try await .decode(run(["jobs", "--json", "--days", String(JobsReport.days)], timeout: timeout))
    }

    public func requeue(_ ids: [FoundJob.ID]) async throws(EngineError) -> [JobResult] {
        let timeout = Self.longestRequeue * ids.count
        return try await JobResult.decode(run(["requeue", "--json"] + ids.map(String.init), timeout: timeout))
    }

    public func markApplied(_ ids: [FoundJob.ID]) async throws(EngineError) -> [JobResult] {
        try await JobResult.decode(run(["mark-applied", "--json"] + ids.map(String.init), timeout: timeout))
    }
}
