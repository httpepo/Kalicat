import KalicoCore
import SwiftUI

struct JobGroupTabs: View {
    let jobs: JobsModel
    let didOpen: () -> Void
    @State private var width: CGFloat?

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView(.horizontal) {
                HStack(spacing: 4) {
                    ForEach(JobGroup.allCases, id: \.self) { group in
                        JobGroupTab(
                            group: group, count: jobs.report?[group].count, isSelected: group == jobs.openGroup,
                        ) {
                            jobs.group = group
                            didOpen()
                        }
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            }
            .scrollIndicators(.never)
            .frame(maxWidth: width)
            .onChange(of: jobs.group, initial: true) { scroller.scrollTo(jobs.group, anchor: .center) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Grupos de vagas")
    }
}

private struct JobGroupTab: View {
    let group: JobGroup
    let count: Int?
    let isSelected: Bool
    let open: () -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        Button(action: open) {
            HStack(spacing: 7) {
                Text(group.title)
                    .lettering(.body, isSelected ? .semibold : .medium)
                    .lightsOnHover(isLit: isSelected)
                if let count {
                    Text(count, format: .number)
                        .lettering(.support, isSelected ? .semibold : .medium)
                        .monospacedDigit()
                        .foregroundStyle(isSelected ? .accentText : .textMuted)
                }
            }
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(minHeight: 30 * scale)
        }
        .buttonStyle(.row(radius: 15 * scale, isSelected: isSelected))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(group.title)
        .accessibilityValue(count.map { "\($0)" } ?? "")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, open)
    }
}

struct JobSteps: View {
    let jobs: JobsModel
    let reveal: () -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        let (selected, count) = (jobs.selection.ids.count, jobs.rows.count)
        HStack(spacing: 10) {
            Group {
                if selected > 1 {
                    Text("\(selected) escolhidas")
                } else {
                    Text("\((jobs.position ?? 0) + 1) de \(count)")
                }
            }
            .lettering(.support)
            .monospacedDigit()
            .foregroundStyle(.textMuted)
            .lineLimit(1)
            .fixedSize()
            HStack(spacing: 1) {
                step("Vaga anterior", symbol: "chevron.up", by: -1)
                    .disabled(jobs.position == 0)
                step("Próxima vaga", symbol: "chevron.down", by: 1)
                    .disabled(jobs.position == count - 1)
            }
            .buttonRepeatBehavior(.enabled)
            .padding(3)
            .background { Capsule().fill(.card) }
            .overlay { Capsule().strokeBorder(.line) }
        }
    }

    private func step(_ title: String, symbol: String, by step: Int) -> some View {
        Button {
            jobs.move(by: step)
            reveal()
        } label: {
            Image(systemName: symbol)
                .symbolSize(10, .semibold)
                .lightsOnHover()
                .frame(width: 31 * scale, height: 26 * scale)
        }
        .buttonStyle(.row(radius: 13 * scale, hover: .raised))
        .accessibilityLabel(title)
        .help(title)
    }
}

extension View {
    fileprivate func lightsOnHover(isLit: Bool = false) -> some View {
        modifier(HoverLight(isLit: isLit))
    }
}

private struct HoverLight: ViewModifier {
    let isLit: Bool
    @Environment(\.isRowHovered) private var isHovered
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .foregroundStyle(isLit || isHovered && isEnabled ? .title : .textSecondary)
            .opacity(isEnabled ? 1 : 0.4)
    }
}
