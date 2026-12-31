import AppKit
import KalicoCore
import SwiftUI

struct AttentionSection: View {
    let model: KalicoModel
    let phrasing: Phrasing

    var body: some View {
        let items = Attention.items(
            setup: model.setup, status: model.status, update: model.updates.update, phrasing: phrasing,
        )
        StatusSection(title: "Precisa de atenção") {
            VStack(spacing: 2) {
                ForEach(items) { item in
                    if item.id == .update, let update = model.updates.update {
                        UpdateRow(update: update, updates: model.updates)
                    } else {
                        NoticeRow(kind: item.kind, symbol: item.symbol, title: item.title, detail: item.detail) {
                            if let message = item.engineMessage {
                                EngineMessage(message)
                            }
                        } action: {
                            if let fix = item.fix {
                                FixButton(fix: fix, model: model)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, -12)
            if items.isEmpty {
                Text(model.isUpToDate ? "Nada precisa de atenção." : "Verificando…")
                    .lettering(.body)
                    .foregroundStyle(.textSecondary)
                    .padding(.vertical, 8)
            }
        }
    }
}

private struct FixButton: View {
    private static let modelApp = "app.omlx"

    let fix: Attention.Fix
    let model: KalicoModel
    @Environment(BoardModel.self) private var board
    @Environment(JobsModel.self) private var jobs
    @Environment(ResumeModel.self) private var resume

    var body: some View {
        switch fix {
        case let .edit(file):
            Button(file.editTitle) { open(model.home.url(of: file)) }
        case .openModelApp:
            if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.modelApp) {
                Button("Abrir oMLX") { open(app) }
            }
        case let .openJobs(group):
            Button(group == .failed ? "Ver as falhas" : "Ver as vagas") {
                jobs.group = group
                model.screen = .jobs
            }
        case let .openBoard(card):
            Button("Ver o cartão") {
                board.select(card)
                model.screen = .board
            }
        case let .openResume(section):
            Button("Editar currículo") {
                resume.show(section)
                model.screen = .resume
            }
        }
    }

    private func open(_ file: URL) {
        if !NSWorkspace.shared.open(file) {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        }
    }
}

extension ConfigFile {
    fileprivate var editTitle: String {
        switch self {
        case .masterCV: "Editar currículo"
        case .profileRules: "Editar regras"
        case .qaMemory: "Editar respostas"
        case .engine: "Editar ajustes"
        }
    }
}

extension Attention {
    var kind: Signal.Kind {
        switch severity {
        case .news: .news
        case .problem: .problem
        case .decision: .decision
        case .note: .note
        }
    }

    var symbol: String {
        switch id {
        case .reply: "envelope"
        case .setup, .check, .lastSearch, .failedApplications: "exclamationmark.triangle"
        case .review: "questionmark.circle"
        case .update: severity == .note ? "arrow.down.circle" : "exclamationmark.triangle"
        case .pausedSite, .refusedSources, .failedSources: "hourglass"
        case .missingSkills: "doc.text.magnifyingglass"
        }
    }
}
