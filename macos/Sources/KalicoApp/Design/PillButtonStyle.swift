import SwiftUI

struct PillButtonStyle: ButtonStyle {
    enum Role {
        case primary
        case secondary
        case quiet
        case destructive
    }

    enum Size {
        case small
        case regular
        case large

        fileprivate var height: CGFloat {
            switch self {
            case .small: 26
            case .regular: 32
            case .large: 40
            }
        }

        fileprivate var margin: CGFloat {
            switch self {
            case .small: 11
            case .regular: 14
            case .large: 20
            }
        }

        fileprivate var lettering: Lettering {
            switch self {
            case .small: .support
            case .regular: .name
            case .large: .long
            }
        }
    }

    let role: Role
    let size: Size
    let fillsWidth: Bool

    func makeBody(configuration: Configuration) -> some View {
        Pill(configuration: configuration, role: role, size: size, fillsWidth: fillsWidth)
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static func pill(
        _ role: PillButtonStyle.Role = .secondary, _ size: PillButtonStyle.Size = .regular, fillsWidth: Bool = false,
    ) -> Self {
        PillButtonStyle(role: role, size: size, fillsWidth: fillsWidth)
    }
}

private struct Pill: View {
    let configuration: ButtonStyleConfiguration
    let role: PillButtonStyle.Role
    let size: PillButtonStyle.Size
    let fillsWidth: Bool
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.textScale) private var scale

    var body: some View {
        configuration.label
            .labelStyle(PillLabelStyle())
            .lettering(size.lettering, .semibold)
            .lineLimit(1)
            .foregroundStyle(ink)
            .padding(.horizontal, size.margin)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: size.height * scale)
            .background { Capsule().fill(fill) }
            .overlay { Capsule().strokeBorder(edge) }
            .fixedSize(horizontal: !fillsWidth, vertical: true)
            .contentShape(.capsule)
            .focusRing(.capsule)
            .onHover { isHovered = $0 }
    }

    private var isPressed: Bool {
        configuration.isPressed
    }

    private var ink: AnyShapeStyle {
        guard isEnabled else { return AnyShapeStyle(.textMuted) }
        return switch role {
        case .primary: AnyShapeStyle(.onAccent)
        case .secondary: AnyShapeStyle(.title)
        case .quiet: AnyShapeStyle(isHovered ? .title : .textSecondary)
        case .destructive: AnyShapeStyle(isPressed ? .onDanger : .danger)
        }
    }

    private var fill: AnyShapeStyle {
        guard isEnabled else { return AnyShapeStyle(.raised) }
        return switch role {
        case .primary: AnyShapeStyle(.glow(isPressed ? .pressed : isHovered ? .hovered : .resting))
        case .secondary: AnyShapeStyle(isPressed ? .panel : isHovered ? .raised : .card)
        case .quiet: isHovered ? AnyShapeStyle(isPressed ? .line : .raised) : AnyShapeStyle(.clear)
        case .destructive: AnyShapeStyle(isPressed ? .danger : .dangerSoft)
        }
    }

    private var edge: AnyShapeStyle {
        guard isEnabled else { return AnyShapeStyle(.clear) }
        return switch role {
        case .primary: AnyShapeStyle(.glowEdge)
        case .secondary: AnyShapeStyle(isHovered && !isPressed ? .lineStrong : .line)
        case .quiet: AnyShapeStyle(.clear)
        case .destructive: isHovered && !isPressed ? AnyShapeStyle(.danger) : AnyShapeStyle(.clear)
        }
    }
}

private struct PillLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 7) {
            configuration.icon
                .imageScale(.medium)
            configuration.title
        }
    }
}

struct IconButtonStyle: ButtonStyle {
    var size: CGFloat = 24

    func makeBody(configuration: Configuration) -> some View {
        IconPill(configuration: configuration, size: size)
    }
}

extension ButtonStyle where Self == IconButtonStyle {
    static var icon: Self { IconButtonStyle() }

    static func icon(size: CGFloat) -> Self {
        IconButtonStyle(size: size)
    }
}

private struct IconPill: View {
    let configuration: ButtonStyleConfiguration
    let size: CGFloat
    @State private var isHovered = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.textScale) private var scale

    var body: some View {
        configuration.label
            .labelStyle(.iconOnly)
            .foregroundStyle(isHovered && isEnabled ? .title : .textMuted)
            .opacity(isEnabled ? 1 : 0.5)
            .frame(width: size * scale, height: size * scale)
            .background { Circle().fill(isHovered && isEnabled ? AnyShapeStyle(.raised) : AnyShapeStyle(.clear)) }
            .contentShape(.circle)
            .focusRing(.circle)
            .onHover { isHovered = $0 }
    }
}

extension View {
    func focusRing(_ shape: some InsettableShape) -> some View {
        modifier(FocusRing(shape: shape))
    }
}

private struct FocusRing<Outline: InsettableShape>: ViewModifier {
    let shape: Outline
    @Environment(\.isFocused) private var isFocused

    func body(content: Content) -> some View {
        content
            .focusEffectDisabled()
            .overlay {
                if isFocused {
                    shape
                        .inset(by: -3)
                        .stroke(.accentText, lineWidth: 2)
                }
            }
    }
}
