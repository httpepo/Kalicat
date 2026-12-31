import SwiftUI

struct RowButtonStyle: ButtonStyle {
    let radius: CGFloat
    var isSelected = false
    var hover: Ink = .card

    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration, style: self)
    }
}

extension ButtonStyle where Self == RowButtonStyle {
    static func row(radius: CGFloat, isSelected: Bool = false, hover: Ink = .card) -> Self {
        RowButtonStyle(radius: radius, isSelected: isSelected, hover: hover)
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
            .focusRing(shape)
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
