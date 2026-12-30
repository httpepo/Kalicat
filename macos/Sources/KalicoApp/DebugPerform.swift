#if DEBUG
import Foundation
import KalicoCore

@MainActor
enum DebugPerform {
    static func runWhenAsked() {
        guard let action = ProcessInfo.processInfo.environment["KALICO_PERFORM"] else { return }
        Task { await exit(perform(action) ? 0 : 1) }
        dispatchMain()
    }

    private static func perform(_ action: String) async -> Bool {
        let model = KalicoModel()
        if action == "check" {
            await model.reload()
            describe(model)
            return model.statusError == nil && (try? model.setup?.get()) != nil
        }
        if let isDone = await DebugBoard.perform(action, model) {
            return isDone
        }
        if let isDone = await DebugResume.perform(action, model) {
            return isDone
        }
        if let isDone = await performOnJobs(action, model) {
            return isDone
        }
        guard let command = Command(action) else {
            print("unknown action \(action)")
            return false
        }
        switch await model.perform(command) {
        case let .success(answer):
            print(answer)
            describe(model)
            return true
        case let .failure(error):
            print(error.explanation)
            return false
        case nil:
            return false
        }
    }

    private static func performOnJobs(_ action: String, _ model: KalicoModel) async -> Bool? {
        let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
        guard let name = parts.first, ["jobs", "requeue", "mark-applied"].contains(name) else { return nil }
        let jobs = JobsModel(engine: model.engine, home: model.home)
        await jobs.refresh()
        if name != "jobs" {
            let ids = parts.dropFirst().joined().split(separator: ",").compactMap { FoundJob.ID($0) }
            let action: JobAction = name == "requeue" ? .requeue : .markApplied
            await jobs.perform(JobCommand(action: action, jobs: jobs.jobs(Set(ids))))
        }
        for group in JobGroup.allCases {
            print("\(group.title) \(jobs.report?[group].count ?? 0)")
            for job in jobs.report?[group] ?? [] {
                print("- #\(job.id) \(job.company), \(job.title). \(job.why)")
            }
        }
        if let error = jobs.reportError {
            print(error.explanation)
        }
        if let failure = jobs.failure {
            print("\(failure.title)\n\(failure.message)")
        }
        return jobs.reportError == nil && jobs.failure == nil
    }

    private static func describe(_ model: KalicoModel) {
        let headline = Headline(model)
        print("\(headline.title). \(headline.summary)")
        for item in Attention.items(
            setup: model.setup, status: model.status, update: model.updates.update, phrasing: Phrasing(),
        ) {
            print("- \(item.title). \(item.detail)")
        }
    }
}

extension Command {
    fileprivate init?(_ action: String) {
        let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
        switch (parts.first, parts.dropFirst().first) {
        case ("turn-on", nil): self = .turnOn
        case ("turn-off", nil): self = .turnOff
        case ("pause", nil): self = .pause
        case ("resume", nil): self = .resume
        case let ("import", folder?): self = .importFolder(URL(filePath: folder, directoryHint: .isDirectory))
        default: return nil
        }
    }
}
#endif
