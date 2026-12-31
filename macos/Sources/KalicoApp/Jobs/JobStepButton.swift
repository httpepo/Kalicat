import AppKit
import KalicoCore
import SwiftUI

struct JobStepButton: View {
    let step: JobStep
    let targets: [FoundJob]
    let jobs: JobsModel
    @Environment(Toaster.self) private var toaster

    var body: some View {
        button
            .disabled(!jobs.canTake(step, for: targets))
    }

    @ViewBuilder
    private var button: some View {
        switch step {
        case .open:
            Button(targets.count > 1 ? "Abrir as vagas" : "Abrir a vaga", systemImage: "arrow.up.right.square") {
                targets.openLinks()
            }
            .help(targets.count > [FoundJob].mostOpened ? "Escolha até \([FoundJob].mostOpened) vagas" : "")
        case let .act(action):
            Button(action.title(in: jobs.group), systemImage: action.symbol(in: jobs.group)) {
                Task {
                    if await jobs.choose(action, for: targets) {
                        toaster.show(Toast(text: JobCommand(action: action, jobs: targets).done))
                    }
                }
            }
        }
    }
}

extension JobAction {
    fileprivate func symbol(in group: JobGroup) -> String {
        switch self {
        case .requeue: group.isEvaluatedAgain ? "arrow.clockwise" : "paperplane"
        case .markApplied: "checkmark.circle"
        }
    }
}

extension [FoundJob] {
    func openLinks() {
        for link in links {
            NSWorkspace.shared.open(link)
        }
    }
}
