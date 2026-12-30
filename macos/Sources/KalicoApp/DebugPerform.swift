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

    private static func describe(_ model: KalicoModel) {
        let headline = Headline(model)
        print("\(headline.title). \(headline.summary)")
        for item in Attention.items(setup: model.setup, status: model.status, phrasing: Phrasing()) {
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
