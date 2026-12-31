import SwiftUI

struct Chip: View {
    enum Look {
        case plain
        case outlined
        case missing
    }

    let text: String
    var look = Look.plain

    var body: some View {
        Text(text)
            .lettering(.support, look == .missing ? .semibold : .regular)
            .foregroundStyle(ink)
            .chipShape(look)
    }

    private var ink: Ink {
        switch look {
        case .plain: .text
        case .outlined: .textSecondary
        case .missing: .accentText
        }
    }
}

extension View {
    func chipShape(_ look: Chip.Look = .plain, height: CGFloat = 24, margin: CGFloat = 10) -> some View {
        modifier(ChipShape(look: look, height: height, margin: margin))
    }
}

private struct ChipShape: ViewModifier {
    let look: Chip.Look
    let height: CGFloat
    let margin: CGFloat
    @Environment(\.textScale) private var scale

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, margin)
            .frame(minHeight: height * scale)
            .background { RoundedRectangle(cornerRadius: height * scale / 2).fill(fill) }
            .overlay {
                RoundedRectangle(cornerRadius: height * scale / 2)
                    .strokeBorder(look == .outlined ? AnyShapeStyle(.lineStrong) : AnyShapeStyle(.clear))
            }
    }

    private var fill: AnyShapeStyle {
        switch look {
        case .plain: AnyShapeStyle(.raised)
        case .outlined: AnyShapeStyle(.clear)
        case .missing: AnyShapeStyle(.accentSoft)
        }
    }
}

struct Tag: View {
    let text: String
    let symbol: String
    var height: CGFloat = 20

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .symbolSize(9)
            Text(text)
                .lettering(.detail, .semibold)
        }
        .foregroundStyle(.textSecondary)
        .chipShape(height: height, margin: 8)
    }
}

struct Keycaps: View {
    let keys: [String]
    @Environment(\.textScale) private var scale

    init(_ keys: String...) {
        self.init(keys)
    }

    init(_ keys: [String]) {
        self.keys = keys
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { key in
                Text(key)
                    .lettering(.detail, .semibold)
                    .foregroundStyle(.text)
                    .padding(.horizontal, 5)
                    .frame(minWidth: 22 * scale, minHeight: 20 * scale)
                    .background(.card, in: .rect(cornerRadius: 5))
                    .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.lineStrong) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
