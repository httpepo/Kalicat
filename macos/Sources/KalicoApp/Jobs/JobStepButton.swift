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
            let command = JobCommand(action: action, jobs: targets)
            Button(command.title, systemImage: command.symbol) {
                Task {
                    if await jobs.choose(action, for: targets) {
                        toaster.show(Toast(text: command.done))
                    }
                }
            }
        }
    }
}

extension JobCommand {
    fileprivate var symbol: String {
        switch action {
        case .requeue: isReevaluation ? "arrow.clockwise" : "paperplane"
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
