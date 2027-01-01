import KalicoCore
import SwiftUI

enum JobsFocus {
    case search
    case list
}

struct JobsView: View {
    let jobs: JobsModel
    @Environment(Toaster.self) private var toaster
    @FocusState private var focus: JobsFocus?

    var body: some View {
        ScrollViewReader { scroller in
            VStack(spacing: 0) {
                ScreenHeader(title: Screen.jobs.title) {
                    JobGroupTabs(jobs: jobs) { focus = .list }
                } trailing: {
                    if jobs.position != nil {
                        JobSteps(jobs: jobs) { scroller.reveal(jobs) }
                    }
                }
                if jobs.report != nil, let error = jobs.reportError {
                    NoticeRow(
                        kind: .problem, symbol: "exclamationmark.triangle",
                        title: "Não foi possível atualizar as vagas", detail: "A lista pode estar desatualizada.",
                    ) {
                        EngineMessage(error.explanation)
                    } action: {
                        refreshButton
                    }
                    .padding(.horizontal, 12)
                }
                content(scroller)
            }
        }
        .navigationSubtitle(jobs.report.map { "\($0.jobs.count) encontradas sem envio" } ?? "")
        .asks(question)
        .tells(failure)
        .task { await jobs.refresh() }
    }

    @ViewBuilder
    private func content(_ scroller: ScrollViewProxy) -> some View {
        if let report = jobs.report {
            TimelineView(.everyMinute) { moment in
                let phrasing = Phrasing(now: moment.date)
                GeometryReader { area in
                    HStack(spacing: 0) {
                        VStack(spacing: 0) {
                            if !report.jobs.isEmpty {
                                JobSearchField(jobs: jobs, focus: $focus)
                            }
                            JobsList(jobs: jobs, phrasing: phrasing, focus: $focus) { scroller.reveal(jobs) }
                                .onChange(of: jobs.search) { scroller.followSearch(of: jobs) }
                        }
                        .frame(width: min(max(area.size.width * 0.42, 280), 436))
                        Rectangle()
                            .fill(.line)
                            .frame(width: 1)
                            .accessibilityHidden(true)
                        JobPane(
                            jobs: jobs, phrasing: phrasing, margin: min(max(area.size.width * 0.05, 20), 56),
                        )
                    }
                }
            }
        } else if let error = jobs.reportError {
            EmptyState(mood: .failed, title: "As vagas não abriram", text: "O Kalicat não conseguiu ler a lista.") {
                EngineMessage(error.explanation)
                refreshButton
            }
        } else {
            SearchingLabel("Abrindo as vagas…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var refreshButton: some View {
        Button("Tentar de novo") { Task { await jobs.refresh() } }
    }

    private var question: Binding<Question?> {
        Binding(
            get: {
                jobs.asking.map { command in
                    Question(
                        title: command.question,
                        message: command.warning(cooldownDays: jobs.cooldownDays, Phrasing()),
                        answer: command.title,
                    ) {
                        Task {
                            if await jobs.perform(command) {
                                toaster.show(Toast(text: command.done))
                            }
                        }
                    }
                }
            },
            set: { jobs.isAsking = $0 != nil },
        )
    }

    private var failure: Binding<Notice?> {
        Binding(
            get: { jobs.failure.map { Notice(title: $0.title, message: $0.message) } },
            set: { jobs.isShowingFailure = $0 != nil },
        )
    }
}

extension ScrollViewProxy {
    @MainActor
    fileprivate func followSearch(of jobs: JobsModel) {
        if jobs.isSearching, let top = jobs.sections.first {
            scrollTo(top.id, anchor: .top)
        } else {
            reveal(jobs)
        }
    }

    @MainActor
    fileprivate func reveal(_ jobs: JobsModel) {
        if jobs.position == 0, let top = jobs.sections.first {
            scrollTo(top.id)
        } else if let position = jobs.position {
            scrollTo(jobs.rows[position].rowID)
        }
    }
}
