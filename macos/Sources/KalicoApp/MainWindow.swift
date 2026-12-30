import AppKit
import KalicoCore
import SwiftUI

enum Screen: CaseIterable, Identifiable {
    case status

    var id: Self {
        self
    }

    var title: String {
        switch self {
        case .status: "Status"
        }
    }

    var symbol: String {
        switch self {
        case .status: "waveform.path.ecg"
        }
    }
}

struct MainWindow: View {
    @Bindable var model: KalicoModel
    @State private var screen = Screen.status
    @State private var isVisible = NSApplication.shared.occlusionState.contains(.visible)

    var body: some View {
        NavigationSplitView {
            List(Screen.allCases, selection: Binding(get: { screen }, set: { screen = $0 ?? screen })) { screen in
                Label(screen.title, systemImage: screen.symbol)
            }
            .navigationSplitViewColumnWidth(190)
            .safeAreaInset(edge: .bottom) {
                HealthBadge(headline: Headline(model))
            }
        } detail: {
            switch screen {
            case .status: StatusView(model: model)
            }
        }
        .alert(
            model.failure?.title ?? "", isPresented: $model.isShowingFailure, presenting: model.failure,
            actions: { _ in }, message: { failure in Text(failure.error.explanation) },
        )
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeOcclusionStateNotification)) { _ in
            isVisible = NSApplication.shared.occlusionState.contains(.visible)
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
