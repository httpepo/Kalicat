import SwiftUI

struct Signal: View {
    enum Kind {
        case news
        case problem
        case decision
        case note
        case done
    }

    let kind: Kind
    let symbol: String
    @Environment(\.textScale) private var scale

    var body: some View {
        Image(systemName: symbol)
            .symbolSize(13, .semibold)
            .foregroundStyle(ink)
            .frame(width: 30 * scale, height: 30 * scale)
            .background { Circle().fill(fill) }
            .overlay { Circle().strokeBorder(kind == .news ? AnyShapeStyle(.glowEdge) : AnyShapeStyle(.clear)) }
            .accessibilityHidden(true)
    }

    private var ink: Ink {
        switch kind {
        case .news: .onAccent
        case .problem: .onDanger
        case .decision, .done: .accentText
        case .note: .textSecondary
        }
    }

    private var fill: AnyShapeStyle {
        switch kind {
        case .news: AnyShapeStyle(.glow)
        case .problem: AnyShapeStyle(.danger)
        case .decision: AnyShapeStyle(.accentSoft)
        case .note, .done: AnyShapeStyle(.raised)
        }
    }
}

struct NoticeRow<Note: View, Action: View>: View {
    let kind: Signal.Kind
    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder let note: Note
    @ViewBuilder let action: Action
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 12) {
            Signal(kind: kind, symbol: symbol)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .lettering(.name)
                    .foregroundStyle(.title)
                Text(detail)
                    .lettering(.support)
                    .foregroundStyle(.textSecondary)
                note
            }
            .readAsOneText()
            .frame(maxWidth: .infinity, alignment: .leading)
            action
                .buttonStyle(.pill(.secondary, .small))
        }
        .padding(12)
        .background(isHovered ? AnyShapeStyle(.card) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 12))
        .onHover { isHovered = $0 }
    }
}

extension NoticeRow where Note == EmptyView {
    init(
        kind: Signal.Kind, symbol: String, title: String, detail: String, @ViewBuilder action: () -> Action,
    ) {
        self.init(kind: kind, symbol: symbol, title: title, detail: detail, note: { EmptyView() }, action: action)
    }
}

struct EngineMessage: View {
    private let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .lettering(.detail)
            .foregroundStyle(.textMuted)
            .lineLimit(3)
            .textSelection(.enabled)
            .help(text)
    }
}

struct SearchingLabel: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        HStack(spacing: 8) {
            Eye(mood: .searching)
                .frame(width: 16, height: 16)
            Text(text)
                .lettering(.body)
                .foregroundStyle(.textSecondary)
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    func readAsOneText() -> some View {
        accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityHint("")
    }
}
