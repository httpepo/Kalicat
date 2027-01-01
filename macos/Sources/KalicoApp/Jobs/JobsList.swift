import AppKit
import KalicoCore
import SwiftUI

struct JobsList: View {
    private static let typingPause: TimeInterval = 1
    private static let ringRoom: CGFloat = 5

    let jobs: JobsModel
    let phrasing: Phrasing
    @FocusState.Binding var focus: JobsFocus?
    let reveal: () -> Void
    @State private var showsCursor = false
    @State private var typed = ""
    @State private var typedAt = Date.distantPast

    var body: some View {
        VStack(spacing: 0) {
            if jobs.sections.isEmpty {
                Color.clear
            } else {
                rows
                    .id(jobs.openGroup)
            }
        }
        .focusable()
        .focused($focus, equals: .list)
        .focusEffectDisabled()
        .onAppear {
            if focus != .search {
                focus = .list
            }
        }
        .onChange(of: jobs.openGroup) { showsCursor = false }
        .onKeyPress(keys: [.upArrow, .downArrow], action: move)
        .onKeyPress(.return) {
            jobs.selected.openLinks()
            return .handled
        }
        .onKeyPress(characters: .alphanumerics.union(.whitespaces), action: type)
        .onExitCommand(perform: jobs.isSearching ? { jobs.search = "" } : nil)
        .onCommand(#selector(NSResponder.selectAll(_:)), perform: jobs.selectAll)
    }

    private var rows: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(jobs.sections) { section in
                    SectionTitle(section: section)
                        .id(section.id)
                    ForEach(section.jobs, id: \.rowID) { job in
                        JobRow(
                            job: job, jobs: jobs, phrasing: phrasing, isSelected: jobs.selection.ids.contains(job.id),
                            showsFocus: focus == .list && showsCursor && jobs.selection.cursor == job.id,
                            click: { click(job) },
                        )
                        .padding(.bottom, job.id == section.jobs.last?.id ? 10 : 1)
                    }
                }
            }
            .padding(EdgeInsets(top: -Self.ringRoom, leading: 12, bottom: 16 - Self.ringRoom, trailing: 4))
        }
        .contentMargins(.vertical, Self.ringRoom, for: .scrollContent)
        .scrollIndicators(.never)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Lista de vagas")
    }

    private func click(_ job: FoundJob) {
        focus = .list
        showsCursor = false
        guard let event = NSApplication.shared.currentEvent, event.type == .leftMouseUp else {
            return jobs.select(job.id)
        }
        if event.modifierFlags.contains(.shift) {
            jobs.extendSelection(to: job.id)
        } else if event.modifierFlags.contains(.command) {
            jobs.toggle(job.id)
        } else {
            jobs.select(job.id)
            if event.clickCount == 2 {
                [job].openLinks()
            }
        }
    }

    private func move(_ press: KeyPress) -> KeyPress.Result {
        let step = press.modifiers.contains(.option) ? jobs.rows.count : 1
        jobs.move(by: press.key == .upArrow ? -step : step, extending: press.modifiers.contains(.shift))
        showsCursor = true
        reveal()
        return .handled
    }

    private func type(_ press: KeyPress) -> KeyPress.Result {
        let now = Date.now
        let isGoingOn = now.timeIntervalSince(typedAt) < Self.typingPause && typed != press.characters
        guard
            press.modifiers.isDisjoint(with: [.command, .control, .option]), isGoingOn || press.characters != " "
        else { return .ignored }
        typed = isGoingOn ? typed + press.characters : press.characters
        typedAt = now
        jobs.select(companyStartingWith: typed)
        showsCursor = true
        reveal()
        return .handled
    }
}

extension FoundJob {
    struct RowID: Hashable {
        let section: JobSection
        let job: FoundJob.ID
    }

    var rowID: RowID {
        RowID(section: section, job: id)
    }
}

private struct SectionTitle: View {
    let section: JobsReport.Section
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(spacing: 8) {
            Text(section.id.title)
                .lettering(.support, .semibold)
                .foregroundStyle(.textSecondary)
            Text(section.jobs.count, format: .number)
                .lettering(.support, .semibold)
                .monospacedDigit()
                .foregroundStyle(.textMuted)
        }
        .lineLimit(1)
        .padding(.horizontal, 12)
        .frame(minHeight: 30 * scale)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct JobRow: View {
    let job: FoundJob
    let jobs: JobsModel
    let phrasing: Phrasing
    let isSelected: Bool
    let showsFocus: Bool
    let click: () -> Void

    var body: some View {
        Button(action: click) { Content(job: job, phrasing: phrasing) }
            .buttonStyle(.row(radius: 10, isSelected: isSelected, takesDoubleClicks: true))
            .focusable(false)
            .overlay {
                if showsFocus {
                    RoundedRectangle(cornerRadius: 10)
                        .inset(by: -3)
                        .stroke(.accentText, lineWidth: 2)
                }
            }
            .contextMenu { RowActions(job: job, jobs: jobs) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(job.company), \(job.title)")
            .accessibilityValue("\(job.why), \(phrasing.ago(job.postedAt))")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default) { jobs.select(job.id) }
            .accessibilityActions {
                Button(isSelected ? "Tirar da escolha" : "Somar à escolha") { jobs.toggle(job.id) }
                RowActions(job: job, jobs: jobs, hidesWhatIsOff: true)
            }
    }

    private struct RowActions: View {
        let job: FoundJob
        let jobs: JobsModel
        var hidesWhatIsOff = false

        var body: some View {
            let targets = jobs.selection.ids.contains(job.id) ? jobs.selected : [job]
            ForEach(targets.steps.filter { !hidesWhatIsOff || jobs.canTake($0, for: targets) }, id: \.self) { step in
                JobStepButton(step: step, targets: targets, jobs: jobs)
            }
        }
    }

    private struct Content: View {
        let job: FoundJob
        let phrasing: Phrasing

        var body: some View {
            HStack(spacing: 12) {
                Monogram(name: job.company, size: 30)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(company)\u{2004}\u{2004}\(Text(job.title).foregroundStyle(.textSecondary))")
                            .lettering(.body)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(phrasing.ago(job.postedAt))
                            .lettering(.detail)
                            .monospacedDigit()
                            .foregroundStyle(.textMuted)
                            .fixedSize()
                    }
                    Text(job.why)
                        .lettering(.support)
                        .foregroundStyle(.textMuted)
                }
                .lineLimit(1)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }

        private var company: Text {
            Text(job.company)
                .fontWeight(.semibold)
                .foregroundStyle(.title)
        }
    }
}
