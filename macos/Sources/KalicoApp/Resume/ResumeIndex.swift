import KalicoCore
import SwiftUI

struct ResumeIndex: View {
    let resume: ResumeModel
    @FocusState private var isFocused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 2) {
                ForEach(ResumeSection.allCases) { section in
                    let isCurrent = section == resume.section
                    SectionRow(title: section.title, count: resume.count(in: section), isCurrent: isCurrent) {
                        resume.go(to: section)
                    }
                    .overlay {
                        if isCurrent, isFocused {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(.accentText, lineWidth: 2)
                        }
                    }
                }
            }
            .background {
                Color.clear
                    .focusable()
                    .focused($isFocused)
                    .focusEffectDisabled()
                    .onMoveCommand(perform: move)
                    .accessibilityHidden(true)
            }
            .padding(EdgeInsets(top: 4, leading: 14, bottom: 16, trailing: 0))
        }
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Seções do currículo")
    }

    private func move(_ direction: MoveCommandDirection) {
        let sections = ResumeSection.allCases
        guard let place = sections.firstIndex(of: resume.section) else { return }
        let next = switch direction {
        case .up: place - 1
        case .down: place + 1
        default: place
        }
        if next != place, sections.indices.contains(next) {
            resume.go(to: sections[next])
        }
    }
}

private struct SectionRow: View {
    let title: String
    let count: Int
    let isCurrent: Bool
    let open: () -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        Button(action: open) {
            Content(title: title, count: count, isCurrent: isCurrent)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 32 * scale)
        }
        .buttonStyle(.row(radius: 8, isSelected: isCurrent))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(count > 0 ? count.formatted() : "")
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, open)
    }

    private struct Content: View {
        let title: String
        let count: Int
        let isCurrent: Bool
        @Environment(\.isRowHovered) private var isHovered

        var body: some View {
            HStack(spacing: 10) {
                Text(title)
                    .lettering(.body, isCurrent ? .semibold : .medium)
                    .foregroundStyle(isCurrent || isHovered ? .title : .textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if count > 0 {
                    Text(count.formatted())
                        .lettering(.support)
                        .monospacedDigit()
                        .foregroundStyle(.textMuted)
                }
            }
        }
    }
}
