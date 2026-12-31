import SwiftUI

struct LookPage: View {
    @Environment(Preferences.self) private var preferences

    var body: some View {
        SettingsColumn(page: .look, lead: "Vale para todas as janelas do Kalicat, na hora.", width: 872) {
            HStack(alignment: .top, spacing: 26) {
                ForEach(Preferences.Theme.allCases, id: \.self) { theme in
                    ThemeOption(theme: theme, isChosen: preferences.theme == theme) { preferences.theme = theme }
                }
            }
            .padding(4)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Tema")
        }
    }
}

private struct ThemeOption: View {
    let theme: Preferences.Theme
    let isChosen: Bool
    let choose: () -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 10) {
                ThemePreview(theme: theme)
                    .overlay {
                        RoundedRectangle(cornerRadius: 14)
                            .inset(by: isChosen ? -4 : -1)
                            .strokeBorder(isChosen ? .accentText : .lineStrong, lineWidth: isChosen ? 2 : 1)
                    }
                HStack(alignment: .top, spacing: 9) {
                    ChoiceMark(isChosen: isChosen)
                        .frame(height: 18 * scale)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(theme.title)
                            .lettering(.long, .semibold)
                            .padding(.vertical, -2 * scale)
                            .foregroundStyle(.title)
                        Text(theme.detail)
                            .lettering(.support)
                            .foregroundStyle(.textMuted)
                    }
                }
                .padding(.horizontal, 2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .focusRing(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(theme.title). \(theme.detail)")
        .accessibilityAddTraits(isChosen ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, choose)
    }
}

private struct ThemePreview: View {
    let theme: Preferences.Theme

    var body: some View {
        ZStack {
            if theme != .light {
                MiniWindow()
                    .environment(\.colorScheme, .dark)
            }
            if theme != .dark {
                MiniWindow()
                    .environment(\.colorScheme, .light)
                    .clipShape(LightSide(isWhole: theme == .light))
            }
        }
        .aspectRatio(16 / 11, contentMode: .fit)
        .clipShape(.rect(cornerRadius: 14))
    }
}

private struct LightSide: Shape {
    let isWhole: Bool

    func path(in rect: CGRect) -> Path {
        guard !isWhole else { return Path(rect) }
        return Path { path in
            path.addLines([
                CGPoint(x: rect.width * 0.58, y: 0), CGPoint(x: rect.width, y: 0),
                CGPoint(x: rect.width, y: rect.height), CGPoint(x: rect.width * 0.42, y: rect.height),
            ])
        }
    }
}

private struct MiniWindow: View {
    var body: some View {
        GeometryReader { window in
            HStack(spacing: 9) {
                sidebar
                    .frame(width: (window.size.width - 14) * 0.27)
                content
            }
            .padding(7)
        }
        .background(.window)
        .environment(\.isStill, true)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            Bar(share: 0.6, ink: .wordmark)
            Bar(share: 0.88)
                .padding(.top, 4)
            Bar(share: 0.7)
            Bar(share: 0.78)
            Spacer(minLength: 0)
            Eye(mood: .working)
                .frame(width: 13, height: 13)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 9)
        .card(radius: 8, fill: .panel)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 7) {
            Bar(share: 0.44, height: 8, ink: .title)
            Bar(share: 0.92)
                .padding(.top, 3)
            Bar(share: 0.8)
            Bar(share: 0.86)
            Spacer(minLength: 0)
            GeometryReader { row in
                HStack(spacing: 5) {
                    Capsule()
                        .fill(.glow)
                        .frame(width: row.size.width * 0.38)
                    Capsule()
                        .fill(.raised)
                        .overlay { Capsule().strokeBorder(.line) }
                        .frame(width: row.size.width * 0.26)
                }
            }
            .frame(height: 13)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 9)
    }
}

private struct Bar: View {
    let share: CGFloat
    var height: CGFloat = 5
    var ink: Ink = .lineStrong

    var body: some View {
        GeometryReader { row in
            RoundedRectangle(cornerRadius: 3)
                .fill(ink)
                .frame(width: row.size.width * share)
        }
        .frame(height: height)
    }
}

extension Preferences.Theme {
    fileprivate var title: String {
        switch self {
        case .dark: "Escuro"
        case .light: "Claro"
        case .system: "Igual ao Mac"
        }
    }

    fileprivate var detail: String {
        switch self {
        case .dark: "O padrão do Kalicat."
        case .light: "Para lugares com muita luz."
        case .system: "Muda junto com o sistema."
        }
    }
}
