import AppKit
import KalicoCore
import SwiftUI

struct JobStepButton: View {
    let step: JobStep
    let targets: [FoundJob]
    let jobs: JobsModel
    @Environment(Toaster.self) private var toaster

    var body: some View {
        switch step {
        case .open:
            Button(targets.count > 1 ? "Abrir as vagas" : "Abrir a vaga", systemImage: "arrow.up.right.square") {
                targets.openLinks()
            }
            .disabled(targets.links.isEmpty)
            .help(targets.count > [FoundJob].mostOpened ? "Escolha até \([FoundJob].mostOpened) vagas" : "")
        case let .act(action):
            Button(action.title(in: jobs.group), systemImage: action.symbol(in: jobs.group)) {
                Task {
                    if await jobs.choose(action, for: targets) {
                        toaster.show(Toast(text: JobCommand(action: action, jobs: targets).done))
                    }
                }
            }
            .disabled(!jobs.canPerform(action, on: targets))
        }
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
