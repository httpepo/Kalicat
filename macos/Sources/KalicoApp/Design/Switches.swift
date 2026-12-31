import SwiftUI

struct GlowToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            configuration.label
        }
        .buttonStyle(GlowSwitchStyle(isOn: configuration.isOn))
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

extension ToggleStyle where Self == GlowToggleStyle {
    static var glow: Self { GlowToggleStyle() }
}

private struct GlowSwitchStyle: ButtonStyle {
    let isOn: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration _: Configuration) -> some View {
        Capsule()
            .fill(isOn ? AnyShapeStyle(.glow) : AnyShapeStyle(.raised))
            .overlay { Capsule().strokeBorder(isOn ? AnyShapeStyle(.glowEdge) : AnyShapeStyle(.lineStrong)) }
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(isOn ? .onAccent : .textSecondary)
                    .frame(width: 18, height: 18)
                    .padding(.horizontal, 3)
            }
            .frame(width: 44, height: 24)
            .opacity(isEnabled ? 1 : 0.45)
            .contentShape(.capsule)
            .focusRing(.capsule)
            .animation(.easeOut(duration: 0.18), value: isOn)
    }
}

struct EyeSwitchStyle: ToggleStyle {
    let mood: EyeMood

    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            configuration.label
        }
        .buttonStyle(EyeKnobStyle(isOn: configuration.isOn, mood: mood))
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }
        }
    }
}

extension ToggleStyle where Self == EyeSwitchStyle {
    static func eye(_ mood: EyeMood) -> Self {
        EyeSwitchStyle(mood: mood)
    }
}

private struct EyeKnobStyle: ButtonStyle {
    let isOn: Bool
    let mood: EyeMood
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration _: Configuration) -> some View {
        Capsule()
            .fill(fill)
            .overlay { Capsule().strokeBorder(edge) }
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    .fill(isOn ? .onAccent : .lineStrong)
                    .frame(width: 32, height: 32)
                    .overlay { Eye(mood: mood, colors: .knob).frame(width: 26, height: 26) }
                    .padding(.horizontal, 4)
            }
            .frame(width: 76, height: 40)
            .opacity(isEnabled ? 1 : 0.6)
            .contentShape(.capsule)
            .focusRing(.capsule)
            .animation(.lid(0.28), value: isOn)
    }

    private var isEmber: Bool {
        isOn && mood == .paused
    }

    private var fill: AnyShapeStyle {
        isEmber ? AnyShapeStyle(.accentSoft) : isOn ? AnyShapeStyle(.glow) : AnyShapeStyle(.raised)
    }

    private var edge: AnyShapeStyle {
        isEmber ? AnyShapeStyle(.accentLine) : isOn ? AnyShapeStyle(.glowEdge) : AnyShapeStyle(.lineStrong)
    }
}
