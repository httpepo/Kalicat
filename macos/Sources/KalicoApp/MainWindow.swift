import AppKit
import KalicoCore
import SwiftUI

enum Screen: String, CaseIterable, Identifiable {
    case jobs
    case board
    case resume
    case status

    var id: Self {
        self
    }

    var title: String {
        switch self {
        case .jobs: "Vagas"
        case .board: "Candidaturas"
        case .resume: "Currículo"
        case .status: "Status"
        }
    }

    var symbol: String {
        switch self {
        case .jobs: "tray.full"
        case .board: "rectangle.split.3x1"
        case .resume: "doc.text"
        case .status: "waveform.path.ecg"
        }
    }
}

struct MainWindow: View {
    @Bindable var model: KalicoModel
    @State private var board: BoardModel
    @State private var jobs: JobsModel
    @State private var resume: ResumeModel
    @State private var toaster = Toaster()
    @State private var isVisible = NSApplication.shared.occlusionState.contains(.visible)
    @Environment(AppDelegate.self) private var appDelegate

    init(model: KalicoModel) {
        self.model = model
        board = BoardModel(engine: model.engine, home: model.home)
        jobs = JobsModel(engine: model.engine, home: model.home)
        resume = ResumeModel(engine: model.engine, home: model.home)
    }

    var body: some View {
        HStack(spacing: 0) {
            if let page = model.settingsPage {
                settingsSidebar(page)
                SettingsView(page: page, model: model)
            } else {
                sidebar
                screen
            }
        }
        .windowFrame()
        .toasts(toaster)
        .environment(toaster)
        .environment(board)
        .environment(jobs)
        .environment(resume)
        .tells($model.notice)
        .tells($board.notice)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeOcclusionStateNotification)) { _ in
            isVisible = NSApplication.shared.occlusionState.contains(.visible)
        }
        .onAppear {
            appDelegate.board = board
            appDelegate.resume = resume
        }
        .onChange(of: model.screen) { board.finishNote() }
        .onChange(of: model.settingsPage) { board.finishNote() }
        .savesResumeBeforeClosing(resume, model: model)
        .task(id: model.databaseStamp) {
            if model.databaseStamp != nil {
                await board.refresh()
                await jobs.refreshIfChanged()
            }
        }
        .task {
            for await _ in NotificationCenter.default.notifications(named: .NSCalendarDayChanged) {
                await board.refresh()
            }
        }
        .task(id: isVisible) {
            if isVisible {
                await model.followEngine()
            }
        }
        .task(id: isVisible) {
            if isVisible {
                await resume.followFile()
            }
        }
    }

    @ViewBuilder
    private var screen: some View {
        Group {
            switch model.screen {
            case .jobs: JobsView(jobs: jobs)
            case .board: BoardView(board: board)
            case .resume: ResumeView(model: model, resume: resume)
            case .status: StatusView(model: model)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .navigationTitle(model.screen.title)
    }

    private var sidebar: some View {
        let headline = Headline(model)
        return Sidebar(title: "Telas do Kalicat") {
            Wordmark(height: 23)
                .padding(EdgeInsets(top: 6, leading: 10, bottom: 16, trailing: 10))
            VStack(spacing: 2) {
                ForEach(Screen.allCases) { screen in
                    NavRow(
                        title: screen.title, symbol: screen.symbol, isSelected: screen == model.screen,
                        count: count(of: screen),
                    ) { model.screen = screen }
                }
            }
        } footer: {
            HStack(spacing: 4) {
                StatusBlock(headline: headline, caption: headline.caption) { model.screen = .status }
                Button("Configurações", systemImage: "gearshape") { model.settingsPage = .general }
                    .symbolSize(15)
                    .buttonStyle(.icon(size: 34))
                    .help("Configurações")
            }
        }
    }

    private func settingsSidebar(_ page: SettingsPage) -> some View {
        Sidebar(title: "Configurações") {
            NavRow(title: "Voltar", symbol: "chevron.left") { model.settingsPage = nil }
                .keyboardShortcut(.cancelAction)
                .padding(EdgeInsets(top: 2, leading: 0, bottom: 12, trailing: 0))
            VStack(spacing: 2) {
                ForEach(SettingsPage.allCases) { item in
                    NavRow(
                        title: item.title, symbol: item.symbol, isSelected: item == page,
                        count: item == .updates ? newVersion : nil,
                    ) { model.settingsPage = item }
                }
            }
        } footer: {
            StatusBlock(headline: Headline(model), caption: "Versão \(model.version)") { model.screen = .status }
        }
    }

    private var newVersion: NavRow.Count? {
        model.updates.update.map { NavRow.Count(text: "\($0.version)", asksForYou: true) }
    }

    private func count(of screen: Screen) -> NavRow.Count? {
        let (count, asksForYou) = switch screen {
        case .jobs: (jobs.needsYouCount, true)
        case .board: (board.openCount, false)
        case .resume: (resume.problemCount, true)
        case .status: (0, false)
        }
        return count > 0 ? NavRow.Count(text: count.formatted(), asksForYou: asksForYou) : nil
    }
}

extension KalicoModel {
    fileprivate var notice: Notice? {
        get { failure.map { Notice(title: $0.title, message: $0.error.explanation) } }
        set { isShowingFailure = newValue != nil }
    }
}

extension BoardModel {
    fileprivate var notice: Notice? {
        get { failure.map { Notice(title: $0.title, message: $0.error.explanation) } }
        set { isShowingFailure = newValue != nil }
    }
}
