import AppKit
import KalicoCore
import Observation

@MainActor
@Observable
final class AppDelegate: NSObject, NSApplicationDelegate {
    var board: BoardModel?
    var resume: ResumeModel?
    var settings: SettingsModel?
    var search: SearchRulesModel?

    func applicationShouldTerminate(_ application: NSApplication) -> NSApplication.TerminateReply {
        if let resume, resume.hasChanges, let window = application.mainAppWindow {
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
            window.performClose(nil)
            return .terminateCancel
        }
        guard board?.hasUnsavedWork == true || settings?.hasUnsavedWork == true || search?.hasUnsavedWork == true
        else { return .terminateNow }
        Task {
            await settings?.leave()
            await search?.leave()
            let isSaved = await board?.finish() ?? true
            application.reply(toApplicationShouldTerminate: isSaved || board.map(quitsWithoutSaving) ?? true)
        }
        return .terminateLater
    }

    private func quitsWithoutSaving(_ board: BoardModel) -> Bool {
        guard let failure = board.failure else { return true }
        let alert = NSAlert()
        alert.messageText = failure.title
        alert.informativeText = "\(failure.error.explanation)\n\nSe você sair agora, o texto se perde."
        alert.addButton(withTitle: "Voltar")
        alert.addButton(withTitle: "Sair sem salvar")
        board.isShowingFailure = false
        return alert.runModal() == .alertSecondButtonReturn
    }
}

extension NSApplication {
    var mainAppWindow: NSWindow? {
        windows.first { $0.identifier?.rawValue == "main" }
    }

    func terminateOutsideTheCurrentTask() {
        perform(#selector(terminate), with: nil, afterDelay: 0)
    }
}
