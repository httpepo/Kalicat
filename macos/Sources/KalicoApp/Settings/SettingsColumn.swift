import KalicoCore
import SwiftUI

struct SettingsColumn<Content: View>: View {
    let title: String
    var lead: String?
    var width: CGFloat = 652
    @ViewBuilder let content: Content
    @Environment(\.textScale) private var scale

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                header
                content
            }
            .frame(maxWidth: width * scale)
            .padding(.horizontal, 24)
            .padding(.bottom, 60)
            .frame(maxWidth: .infinity)
        }
        .contentShape(.rect)
        .onTapGesture { NSApplication.shared.mainAppWindow?.makeFirstResponder(nil) }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .lettering(.headline)
                .foregroundStyle(.title)
                .accessibilityAddTraits(.isHeader)
            if let lead {
                Text(lead)
                    .lettering(.long)
                    .foregroundStyle(.textSecondary)
            }
        }
        .padding(.horizontal, 4)
        .padding(.top, 47)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            Color.clear
                .contentShape(.rect)
                .gesture(WindowDragGesture())
        }
    }
}

extension SettingsColumn {
    init(page: SettingsPage, lead: String? = nil, width: CGFloat = 652, @ViewBuilder content: () -> Content) {
        self.init(title: page.title, lead: lead, width: width, content: content)
    }
}

struct WithSettings<Content: View>: View {
    let home: KalicoHome
    @ViewBuilder let content: (EngineSettings) -> Content
    @Environment(SettingsModel.self) private var settings

    var body: some View {
        if let error = settings.readError {
            UnreadableSettings(file: home.url(of: .engine), error: error) {
                Task { await settings.refresh() }
            }
        } else if let current = settings.settings {
            content(current)
        } else {
            SearchingLabel("Lendo os ajustes…")
                .padding(.horizontal, 4)
        }
    }
}

struct UnreadableSettings: View {
    let file: URL
    let error: EngineError
    let tryAgain: () -> Void

    var body: some View {
        CardPanel {
            NoticeRow(
                kind: .problem, symbol: "exclamationmark.triangle", title: "Os ajustes não abriram", detail: detail,
            ) {
                if isBroken {
                    EngineMessage(error.explanation)
                }
            } action: {
                if isBroken {
                    Button("Abrir o arquivo", action: open)
                } else {
                    Button("Tentar de novo", action: tryAgain)
                }
            }
        }
    }

    private var isBroken: Bool {
        if case .failed = error { true } else { false }
    }

    private var detail: String {
        isBroken
            ? "O arquivo \(file.lastPathComponent) tem um erro. Corrija para voltar a mudar os ajustes aqui."
            : error.explanation
    }

    private func open() {
        if !NSWorkspace.shared.open(file) {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        }
    }
}
