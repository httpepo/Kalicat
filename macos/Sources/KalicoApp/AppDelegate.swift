import AppKit
import KalicoCore
import Observation

@MainActor
@Observable
final class AppDelegate: NSObject, NSApplicationDelegate {
    var board: BoardModel?

    func applicationShouldTerminate(_ application: NSApplication) -> NSApplication.TerminateReply {
        guard let board, board.hasUnsavedWork else { return .terminateNow }
        Task {
            let isSaved = await board.finish()
            application.reply(toApplicationShouldTerminate: isSaved || quitsWithoutSaving(board))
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
