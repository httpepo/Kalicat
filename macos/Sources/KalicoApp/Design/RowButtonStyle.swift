import SwiftUI

struct RowButtonStyle: PrimitiveButtonStyle {
    let radius: CGFloat
    var isSelected = false
    var hover: Ink = .card
    var takesDoubleClicks = false

    func makeBody(configuration: Configuration) -> some View {
        FirstClickButton(configuration: configuration, takesDoubleClicks: takesDoubleClicks)
            .buttonStyle(RowLook(style: self))
            .focusRing(.rect(cornerRadius: radius))
    }
}

extension PrimitiveButtonStyle where Self == RowButtonStyle {
    static func row(
        radius: CGFloat, isSelected: Bool = false, hover: Ink = .card, takesDoubleClicks: Bool = false,
    ) -> Self {
        RowButtonStyle(radius: radius, isSelected: isSelected, hover: hover, takesDoubleClicks: takesDoubleClicks)
    }
}

private struct RowLook: ButtonStyle {
    let style: RowButtonStyle

    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration, style: style)
    }
}

private struct Row: View {
    let configuration: ButtonStyleConfiguration
    let style: RowButtonStyle
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: style.radius)
        configuration.label
            .background { shape.fill(fill) }
            .contentShape(shape)
            .onHover { isHovered = $0 }
            .environment(\.isRowHovered, isHovered)
    }

    private var fill: AnyShapeStyle {
        if style.isSelected || configuration.isPressed {
            AnyShapeStyle(.raised)
        } else {
            isHovered ? AnyShapeStyle(style.hover) : AnyShapeStyle(.clear)
        }
    }
}

extension EnvironmentValues {
    @Entry var isRowHovered = false
}
