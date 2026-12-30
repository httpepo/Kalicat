import AppKit
import KalicoCore
import SwiftUI

enum Screen: String, CaseIterable, Identifiable {
    case jobs
    case status

    var id: Self {
        self
    }

    var title: String {
        switch self {
        case .jobs: "Vagas"
        case .status: "Status"
        }
    }

    var symbol: String {
        switch self {
        case .jobs: "tray.full"
        case .status: "waveform.path.ecg"
        }
    }
}

struct MainWindow: View {
    @Bindable var model: KalicoModel
    @State private var jobs: JobsModel
    @State private var isVisible = NSApplication.shared.occlusionState.contains(.visible)

    init(model: KalicoModel) {
        self.model = model
        jobs = JobsModel(engine: model.engine, home: model.home)
    }

    var body: some View {
        NavigationSplitView {
            List(Screen.allCases, selection: Binding(
                get: { model.screen }, set: { model.screen = $0 ?? model.screen },
            )) { screen in
                Label(screen.title, systemImage: screen.symbol)
                    .badge(screen == .jobs ? jobs.needsYouCount : 0)
            }
            .navigationSplitViewColumnWidth(190)
            .safeAreaInset(edge: .bottom) {
                HealthBadge(headline: Headline(model))
            }
        } detail: {
            switch model.screen {
            case .jobs: JobsView(jobs: jobs)
            case .status: StatusView(model: model)
            }
        }
        .environment(jobs)
        .alert(
            model.failure?.title ?? "", isPresented: $model.isShowingFailure, presenting: model.failure,
            actions: { _ in }, message: { failure in Text(failure.error.explanation) },
        )
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeOcclusionStateNotification)) { _ in
            isVisible = NSApplication.shared.occlusionState.contains(.visible)
        }
        .task(id: model.databaseStamp) {
            if model.databaseStamp != nil {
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
