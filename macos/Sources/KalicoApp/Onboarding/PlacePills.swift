import KalicoCore
import SwiftUI

struct PlacePills: View {
    @Binding var places: [SearchRules.Place]

    var body: some View {
        WrappingRow(spacing: 7) {
            ForEach($places) { $place in
                Toggle(place.title, isOn: $place.isOn)
                    .toggleStyle(PillToggleStyle())
            }
        }
    }
}

private struct PillToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            configuration.label
        }
        .buttonStyle(PlacePillStyle(isOn: configuration.isOn))
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

private struct PlacePillStyle: ButtonStyle {
    let isOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        PlacePill(label: configuration.label, isOn: isOn)
    }
}

private struct PlacePill<Label: View>: View {
    let label: Label
    let isOn: Bool
    @State private var isHovered = false
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(spacing: 7) {
            if isOn {
                Image(systemName: "checkmark")
                    .symbolSize(10, .bold)
                    .foregroundStyle(.accentText)
                    .frame(width: 14 * scale)
            }
            label
                .lettering(.body, isOn ? .semibold : .medium)
                .foregroundStyle(isOn || isHovered ? .title : .textSecondary)
        }
        .lineLimit(1)
        .padding(.horizontal, 14)
        .frame(minHeight: 32 * scale)
        .background { Capsule().fill(fill) }
        .overlay { Capsule().strokeBorder(isOn ? AnyShapeStyle(.clear) : AnyShapeStyle(.lineStrong)) }
        .contentShape(.capsule)
        .focusRing(.capsule)
        .onHover { isHovered = $0 }
    }

    private var fill: AnyShapeStyle {
        if isOn {
            AnyShapeStyle(.raised)
        } else {
            isHovered ? AnyShapeStyle(.card) : AnyShapeStyle(.clear)
        }
    }
}
