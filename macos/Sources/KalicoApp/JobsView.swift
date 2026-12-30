import AppKit
import KalicoCore
import SwiftUI

struct JobsView: View {
    let model: KalicoModel
    @Bindable var jobs: JobsModel

    var body: some View {
        VStack(spacing: 0) {
            Picker("Grupo", selection: $jobs.group) {
                ForEach(JobGroup.allCases, id: \.self) { group in
                    Text(jobs.report.map { "\(group.title)  \($0[group].count)" } ?? group.title)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(12)
            if let error = jobs.reportError {
                CardRow(
                    symbol: "exclamationmark.triangle.fill", color: .red,
                    title: "Não foi possível atualizar as vagas", detail: error.explanation, note: {},
                ) {
                    Button("Tentar de novo") { Task { await jobs.refresh() } }
                }
                .padding([.horizontal, .bottom], 12)
            }
            content
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .navigationTitle(Screen.jobs.title)
        .navigationSubtitle(subtitle)
        .toolbar {
            ToolbarItemGroup {
                if jobs.running != nil {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Aguarde")
                }
                JobActions(jobs: jobs, ids: jobs.selection)
            }
        }
        .confirmationDialog(
            jobs.asking?.question ?? "", isPresented: $jobs.isAsking, presenting: jobs.asking,
            actions: { command in
                Button(command.title) { Task { await jobs.perform(command) } }
                Button("Cancelar", role: .cancel) {}
            },
            message: { command in Text(command.warning(cooldownDays: jobs.report?.cooldownDays ?? 0, Phrasing())) },
        )
        .alert(
            jobs.failure?.title ?? "", isPresented: $jobs.isShowingFailure, presenting: jobs.failure,
            actions: { _ in }, message: { failure in Text(failure.message) },
        )
        .task { await jobs.refresh() }
        .onChange(of: model.databaseStamp) {
            Task { await jobs.refreshIfChanged() }
        }
    }

    @ViewBuilder
    private var content: some View {
        if jobs.report == nil {
            if jobs.reportError == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else if jobs.rows.isEmpty {
            ContentUnavailableView(
                jobs.group.emptyTitle, systemImage: Screen.jobs.symbol, description: Text(jobs.group.emptyText),
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            JobsTable(jobs: jobs)
        }
    }

    private var subtitle: String {
        if let running = jobs.running {
            running.progress
        } else if let report = jobs.report {
            "\(report.jobs.count) encontradas sem envio"
        } else {
            ""
        }
    }
}

private struct JobsTable: View {
    private static let rowHeight = 40.0

    @Bindable var jobs: JobsModel

    var body: some View {
        TimelineView(.everyMinute) { moment in
            let phrasing = Phrasing(now: moment.date)
            Table(jobs.rows, selection: $jobs.selection) {
                TableColumn("Empresa") { job in
                    HStack(spacing: 8) {
                        Monogram(company: job.company)
                        Text(job.company)
                            .fontWeight(.medium)
                            .lineLimit(1)
                    }
                    .frame(minHeight: Self.rowHeight - 8)
                }
                .width(min: 120, ideal: 124, max: 220)
                TableColumn("Vaga") { job in
                    Text(job.title)
                        .lineLimit(2)
                }
                .width(min: 120, ideal: 130)
                TableColumn("Por que não foi enviada") { job in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(job.why)
                        if !job.reason.isEmpty {
                            Text(job.reason)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .help(job.reason)
                        }
                    }
                    .lineLimit(1)
                }
                .width(min: 160, ideal: 190)
                TableColumn("Local") { job in
                    Text(job.location)
                        .lineLimit(2)
                }
                .width(min: 80, ideal: 90, max: 180)
                TableColumn("Publicada") { job in
                    Text(phrasing.ago(job.postedAt))
                        .foregroundStyle(.secondary)
                }
                .width(min: 76, ideal: 76, max: 90)
            }
        }
        .steadyRows(jobs.rows.map(\.id), height: Self.rowHeight)
        .contextMenu(forSelectionType: FoundJob.ID.self) { ids in
            if !ids.isEmpty {
                JobActions(jobs: jobs, ids: ids)
            }
        } primaryAction: { ids in
            jobs.jobs(ids).openLinks()
        }
    }

    struct Monogram: View {
        let company: String

        var body: some View {
            Text(company.prefix(1).uppercased())
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(color, in: .rect(cornerRadius: 7))
                .accessibilityHidden(true)
        }

        private var color: Color {
            let hash = company.unicodeScalars.reduce(7) { $0 &* 31 &+ Int($1.value) }
            return Color(hue: Double(abs(hash % 360)) / 360, saturation: 0.5, brightness: 0.72)
        }
    }
}

private struct JobActions: View {
    let jobs: JobsModel
    let ids: Set<FoundJob.ID>

    var body: some View {
        let targets = jobs.jobs(ids)
        let mostOpened = [FoundJob].mostOpened
        Button("Abrir a vaga", systemImage: "arrow.up.right.square") { targets.openLinks() }
            .disabled(targets.links.isEmpty)
            .help(targets.count > mostOpened ? "Selecione até \(mostOpened) vagas" : "Abrir a vaga")
        button(.requeue, symbol: jobs.group == .unfit ? "arrow.clockwise" : "paperplane", targets)
        button(.markApplied, symbol: "checkmark.circle", targets)
    }

    private func button(_ action: JobAction, symbol: String, _ targets: [FoundJob]) -> some View {
        Button(action.title(in: jobs.group), systemImage: symbol) {
            Task { await jobs.choose(action, for: targets) }
        }
        .disabled(!jobs.canPerform(action, on: targets))
        .help(action.title(in: jobs.group))
    }
}

extension [FoundJob] {
    fileprivate static let mostOpened = 10

    fileprivate var links: [URL] {
        count > Self.mostOpened ? [] : compactMap { EngineLinks.web($0.link) }
    }

    fileprivate func openLinks() {
        for link in links {
            NSWorkspace.shared.open(link)
        }
    }
}
