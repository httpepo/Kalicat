#if DEBUG
import Foundation
import KalicoCore

@MainActor
enum DebugResume {
    static func perform(_ action: String, _ model: KalicoModel) async -> Bool? {
        let parts = action.split(separator: ":", maxSplits: 1).map(String.init)
        guard ["show-resume", "save-resume"].contains(parts.first) else { return nil }
        let resume = ResumeModel(engine: model.engine, home: model.home)
        await resume.refresh()
        if parts.first == "save-resume" {
            let file = URL(filePath: parts.dropFirst().joined())
            guard let edited = try? ResumeReport.decode(Data(contentsOf: file)) else {
                print("save-resume needs a file with what cv show printed, edited")
                return false
            }
            resume.draft = edited.resume
            await resume.save()
        }
        describe(resume)
        return resume.isLoaded && !resume.hasChanges
    }

    private static func describe(_ resume: ResumeModel) {
        let companies = resume.draft.experience.filter { !resume.isSpare($0) }.map(\.value.company)
        print("\(resume.draft.personal.name.orEmpty), \(companies)")
        if resume.notice == .saved {
            print(ResumeModel.savedText(isOn: false))
        }
        if resume.disk != .asLoaded {
            print("\(resume.disk)")
        }
        if case let .failed(error) = resume.refusal {
            print(error.explanation)
        }
        if resume.problemCount > 0 {
            print("\(resume.problemsTitle). \(resume.problemsAdvice)")
        }
        for problem in resume.problems {
            print("- \(problem.text) [\(problem.spot?.section.title ?? "arquivo")]")
        }
    }
}
#endif
