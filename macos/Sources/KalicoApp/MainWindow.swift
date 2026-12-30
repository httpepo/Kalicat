import AppKit
import KalicoCore
import SwiftUI

enum Screen: String, CaseIterable, Identifiable {
    case board
    case jobs
    case status

    var id: Self {
        self
    }

    var title: String {
        switch self {
        case .board: "Candidaturas"
        case .jobs: "Vagas"
        case .status: "Status"
        }
    }

    var symbol: String {
        switch self {
        case .board: "rectangle.split.3x1"
        case .jobs: "tray.full"
        case .status: "waveform.path.ecg"
        }
    }
}

struct MainWindow: View {
    @Bindable var model: KalicoModel
    @State private var board: BoardModel
    @State private var jobs: JobsModel
    @State private var isVisible = NSApplication.shared.occlusionState.contains(.visible)
    @Environment(AppDelegate.self) private var appDelegate

    init(model: KalicoModel) {
        self.model = model
        board = BoardModel(engine: model.engine, home: model.home)
        jobs = JobsModel(engine: model.engine, home: model.home)
    }

    var body: some View {
        NavigationSplitView {
            List(Screen.allCases, selection: Binding(
                get: { model.screen }, set: { model.screen = $0 ?? model.screen },
            )) { screen in
                Label(screen.title, systemImage: screen.symbol)
                    .badge(count(of: screen))
            }
            .navigationSplitViewColumnWidth(190)
            .safeAreaInset(edge: .bottom) {
                HealthBadge(headline: Headline(model))
            }
        } detail: {
            switch model.screen {
            case .board: BoardView(model: model, board: board)
            case .jobs: JobsView(jobs: jobs)
            case .status: StatusView(model: model)
            }
        }
        .environment(jobs)
        .alert(
            model.failure?.title ?? "", isPresented: $model.isShowingFailure, presenting: model.failure,
            actions: { _ in }, message: { failure in Text(failure.error.explanation) },
        )
        .alert(
            board.failure?.title ?? "", isPresented: $board.isShowingFailure, presenting: board.failure,
            actions: { _ in }, message: { failure in Text(failure.error.explanation) },
        )
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeOcclusionStateNotification)) { _ in
            isVisible = NSApplication.shared.occlusionState.contains(.visible)
        }
        .onAppear { appDelegate.board = board }
        .onChange(of: model.screen) { board.finishNote() }
        .task(id: model.databaseStamp) {
            if model.databaseStamp != nil {
                await board.refresh()
                await jobs.refreshIfChanged()
            }
        }
        .task { await model.reload() }
        .task(id: isVisible) {
            if isVisible {
                await model.followEngine()
            }
        }
    }

    private func count(of screen: Screen) -> Int {
        switch screen {
        case .board: board.openCount
        case .jobs: jobs.needsYouCount
        case .status: 0
        }
    }
}

private struct HealthBadge: View {
    let headline: Headline

    var body: some View {
        HStack(spacing: 7) {
            Circle()
                .fill(headline.color)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(headline.label)
                .font(.callout)
            Spacer()
        }
        .padding(14)
    }
}
