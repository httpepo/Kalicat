import KalicoCore
import SwiftUI

struct JobPane: View {
    let jobs: JobsModel
    let phrasing: Phrasing
    let margin: CGFloat

    var body: some View {
        let selected = jobs.selected
        Group {
            if selected.isEmpty {
                EmptyState(mood: .working, title: jobs.emptyTitle, text: jobs.emptyText) {
                    if jobs.isSearching {
                        Button("Limpar a busca") { jobs.search = "" }
                    }
                }
                .padding(.bottom, 14)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        if selected.count == 1 {
                            JobDetail(job: selected[0], jobs: jobs, phrasing: phrasing)
                        } else {
                            SeveralJobs(selected: selected, jobs: jobs, phrasing: phrasing)
                        }
                    }
                    .frame(maxWidth: 640, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(EdgeInsets(top: 26, leading: margin, bottom: 40, trailing: margin))
                }
                .scrollIndicators(.never)
                .id(selected.count == 1 ? selected[0].id : nil)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: jobs.detailsRequest) { await jobs.readDetails() }
    }
}

private struct SeveralJobs: View {
    private static let mostDrawn = 6

    let selected: [FoundJob]
    let jobs: JobsModel
    let phrasing: Phrasing

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: -10) {
                ForEach(selected.prefix(Self.mostDrawn)) { job in
                    Monogram(name: job.company, size: 44)
                        .padding(2)
                        .background(.window, in: .rect(cornerRadius: 14))
                }
            }
            .padding(-2)
            Text(selected.title)
                .lettering(.headline)
                .foregroundStyle(.title)
                .accessibilityAddTraits(.isHeader)
            Text(selected.names(phrasing))
                .lettering(.body)
                .foregroundStyle(.textSecondary)
        }
        JobControls(jobs: jobs, targets: selected, hint: selected.hint)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(radius: 16)
    }
}

struct JobControls: View {
    let jobs: JobsModel
    let targets: [FoundJob]
    let hint: String?

    var body: some View {
        let main = targets.mainStep
        VStack(alignment: .leading, spacing: 10) {
            FlowLayout(spacing: 8, lineSpacing: 8) {
                ForEach(targets.steps, id: \.self) { step in
                    JobStepButton(step: step, targets: targets, jobs: jobs)
                        .buttonStyle(.pill(step == main ? .primary : .secondary))
                }
            }
            if let running = jobs.running {
                SearchingLabel(running.progress)
            } else if let hint {
                Text(hint)
                    .lettering(.support)
                    .foregroundStyle(.textMuted)
            }
        }
    }
}
