import KalicoCore
import SwiftUI

struct JobDetail: View {
    let job: FoundJob
    let jobs: JobsModel
    let phrasing: Phrasing

    var body: some View {
        let reading = jobs.details(of: job.id)
        let details = try? reading?.get()
        header(details)
        DecisionCard(job: job, details: details, jobs: jobs, phrasing: phrasing)
        switch reading {
        case nil:
            LateLabel(text: "Lendo a vaga…")
        case let .success(details):
            if !details.description.isEmpty {
                PostingText(text: details.description)
            }
        case let .failure(error):
            NoticeRow(
                kind: .problem, symbol: "exclamationmark.triangle", title: "O texto da vaga não abriu",
                detail: "Tente de novo ou abra a vaga no site.",
            ) {
                EngineMessage(error.explanation)
            } action: {
                Button("Tentar de novo") { Task { await jobs.readDetails() } }
            }
        }
    }

    private func header(_ details: JobDetails?) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Monogram(name: job.company, size: 44)
                VStack(alignment: .leading, spacing: 0) {
                    Text(job.company)
                        .lettering(.reading, .semibold)
                        .foregroundStyle(.title)
                    Text(job.posted(phrasing))
                        .lettering(.support)
                        .monospacedDigit()
                        .foregroundStyle(.textMuted)
                }
            }
            Text(job.title)
                .lettering(.headline)
                .foregroundStyle(.title)
                .accessibilityAddTraits(.isHeader)
            FlowLayout(spacing: 20) { facts(details) }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func facts(_ details: JobDetails?) -> some View {
        let place = job.place(details, phrasing)
        if !place.isEmpty {
            Fact(name: "Local", symbol: "mappin", text: place)
        }
        if let salary = details?.salary {
            Fact(name: "Salário", symbol: "banknote", text: phrasing.salary(salary))
        }
    }
}

private struct Fact: View {
    let name: String
    let symbol: String
    let text: String
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .symbolSize(11)
                .foregroundStyle(.textMuted)
                .frame(width: 16 * scale)
            Text(text)
                .lettering(.body)
                .foregroundStyle(.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(text)
        .accessibilityAddTraits(.isStaticText)
    }
}

private struct DecisionCard: View {
    let job: FoundJob
    let details: JobDetails?
    let jobs: JobsModel
    let phrasing: Phrasing

    var body: some View {
        let missing = job.missingSkills(details)
        let matched = details?.skills.matched ?? []
        let engineText = job.engineText(details)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(job.why)
                    .lettering(.name)
                    .foregroundStyle(.accentText)
                    .accessibilityAddTraits(.isHeader)
                Text(job.explanation(details, cooldownDays: jobs.report?.cooldownDays ?? 0, phrasing))
                    .lettering(.reading)
                    .foregroundStyle(.text)
                    .textSelection(.enabled)
                if !engineText.isEmpty {
                    EngineMessage(engineText)
                }
            }
            if !missing.isEmpty || !matched.isEmpty {
                Rule()
                Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 10) {
                    if !missing.isEmpty {
                        SkillRow(title: "Falta", skills: missing, look: .missing)
                    }
                    if !matched.isEmpty {
                        SkillRow(title: "Você tem", skills: matched, look: .outlined)
                    }
                }
            }
            JobControls(jobs: jobs, targets: [job], hint: job.hint(jobs.pace))
                .padding(.top, 2)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 16)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Por que não foi enviada")
    }
}

private struct SkillRow: View {
    let title: String
    let skills: [String]
    let look: Chip.Look
    @Environment(\.textScale) private var scale

    var body: some View {
        GridRow {
            Text(title)
                .lettering(.support)
                .foregroundStyle(.textSecondary)
                .frame(minHeight: 24 * scale)
            FlowLayout {
                ForEach(skills, id: \.self) { Chip(text: $0, look: look) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PostingText: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("O que diz a vaga")
                .lettering(.name)
                .foregroundStyle(.title)
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(text.split(separator: "\n\n").enumerated()), id: \.offset) { _, paragraph in
                Text(paragraph)
                    .lettering(.long)
                    .foregroundStyle(.textSecondary)
                    .textSelection(.enabled)
            }
        }
    }
}

private struct LateLabel: View {
    let text: String
    @State private var isLate = false

    var body: some View {
        SearchingLabel(text)
            .opacity(isLate ? 1 : 0)
            .task {
                if (try? await Task.sleep(for: .milliseconds(600))) != nil {
                    isLate = true
                }
            }
    }
}
