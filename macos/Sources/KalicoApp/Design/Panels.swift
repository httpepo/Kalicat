import SwiftUI

struct Rule: View {
    var body: some View {
        Rectangle()
            .fill(.line)
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

struct CardPanel<Content: View>: View {
    var radius: CGFloat = 12
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    if row.id != rows.first?.id {
                        Rule()
                    }
                    row
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(1)
        .card(radius: radius)
    }
}

extension View {
    func card(radius: CGFloat = 12, fill: Ink = .card, edge: Ink = .line) -> some View {
        clipShape(.rect(cornerRadius: radius))
            .background(fill, in: .rect(cornerRadius: radius))
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(edge) }
    }
}

struct SettingGroup<Content: View>: View {
    var title: String?
    var note: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let title {
                Text(title)
                    .lettering(.name)
                    .foregroundStyle(.title)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)
            }
            CardPanel { content }
            if let note {
                Text(note)
                    .lettering(.support)
                    .foregroundStyle(.textMuted)
                    .padding(.horizontal, 4)
            }
        }
    }
}

struct SettingRow<Icon: View, Control: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder let icon: Icon
    @ViewBuilder let control: Control
    @Environment(\.textScale) private var scale

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) {
                icon
                texts
                control
            }
            HStack(alignment: .top, spacing: 20) {
                icon
                VStack(alignment: .leading, spacing: 10) {
                    texts
                    control
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 58 * scale)
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .lettering(.body, .medium)
                .foregroundStyle(.text)
            if let detail {
                Text(detail)
                    .lettering(.support)
                    .foregroundStyle(.textMuted)
            }
        }
        .frame(idealWidth: 200 * scale, maxWidth: .infinity, alignment: .leading)
    }
}

extension SettingRow where Icon == EmptyView {
    init(title: String, detail: String? = nil, @ViewBuilder control: () -> Control) {
        self.init(title: title, detail: detail, icon: { EmptyView() }, control: control)
    }
}

struct SettingSwitch: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool

    var body: some View {
        SettingRow(title: title, detail: detail) {
            Toggle(title, isOn: $isOn)
                .toggleStyle(.glow)
                .labelsHidden()
        }
    }
}

struct ChoiceMark: View {
    let isChosen: Bool

    var body: some View {
        Circle()
            .fill(isChosen ? AnyShapeStyle(.glow) : AnyShapeStyle(.clear))
            .overlay {
                Circle().strokeBorder(isChosen ? AnyShapeStyle(.glowEdge) : AnyShapeStyle(.lineStrong), lineWidth: 1.5)
            }
            .overlay {
                if isChosen {
                    Image(systemName: "checkmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.onAccent)
                }
            }
            .frame(width: 18, height: 18)
            .accessibilityHidden(true)
    }
}

struct ChoiceRow: View {
    let title: String
    var detail: String?
    var isMonospaced = false
    let isChosen: Bool
    let choose: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.textScale) private var scale

    var body: some View {
        Button(action: choose) {
            HStack(alignment: .top, spacing: 13) {
                ChoiceMark(isChosen: isChosen)
                    .frame(height: 18 * scale)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .lettering(.name, isMonospaced ? .regular : .semibold, isMonospaced: isMonospaced)
                        .foregroundStyle(isEnabled ? .title : .textMuted)
                    if let detail {
                        Text(detail)
                            .lettering(.support)
                            .foregroundStyle(.textMuted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .buttonStyle(.row(radius: 0, hover: isEnabled ? .raised : .card))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
