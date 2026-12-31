import AppKit
import KalicoCore
import SwiftUI

struct JobButtons: View {
    let jobs: JobsModel
    let targets: [FoundJob]
    @Environment(Toaster.self) private var toaster

    var body: some View {
        let main = targets.mainStep
        if main == .open {
            openButton(.primary)
        }
        if targets.contains(where: { $0.actions.contains(.requeue) }) {
            button(.requeue, main == .act(.requeue) ? .primary : .secondary)
        }
        button(.markApplied, .secondary)
        if main != .open {
            openButton(.secondary)
        }
    }

    private func openButton(_ role: PillButtonStyle.Role) -> some View {
        Button(targets.count > 1 ? "Abrir as vagas" : "Abrir a vaga", systemImage: "arrow.up.right.square") {
            targets.openLinks()
        }
        .buttonStyle(.pill(role))
        .disabled(targets.links.isEmpty)
        .help(targets.count > [FoundJob].mostOpened ? "Escolha até \([FoundJob].mostOpened) vagas" : "")
    }

    private func button(_ action: JobAction, _ role: PillButtonStyle.Role) -> some View {
        Button(action.title(in: jobs.group), systemImage: action.symbol(in: jobs.group)) {
            Task {
                if await jobs.choose(action, for: targets) {
                    toaster.show(Toast(text: JobCommand(action: action, jobs: targets).done))
                }
            }
        }
        .buttonStyle(.pill(role))
        .disabled(!jobs.canPerform(action, on: targets))
    }
}

extension JobAction {
    fileprivate func symbol(in group: JobGroup) -> String {
        switch self {
        case .requeue: group == .unfit ? "arrow.clockwise" : "paperplane"
        case .markApplied: "checkmark.circle"
        }
    }
}

extension [FoundJob] {
    fileprivate var links: [URL] {
        count > Self.mostOpened ? [] : compactMap { EngineLinks.web($0.link) }
    }

    func openLinks() {
        for link in links {
            NSWorkspace.shared.open(link)
        }
    }
}
