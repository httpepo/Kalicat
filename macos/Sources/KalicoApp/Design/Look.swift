import SwiftUI

extension View {
    func look(_ preferences: Preferences) -> some View {
        modifier(Look(preferences: preferences))
    }
}

private struct Look: ViewModifier {
    let preferences: Preferences
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isStill = preferences.hasLessMotion || reduceMotion
        content
            .environment(\.hasMoreContrast, preferences.hasMoreContrast || contrast == .increased)
            .environment(\.isStill, isStill)
            .environment(\.textScale, CGFloat(preferences.textSize) / 100)
            .environment(preferences)
            .environment(\.locale, Locale(identifier: "pt_BR"))
            .tint(Ink.accentText)
            .transaction { change in
                if isStill {
                    change.animation = nil
                }
            }
    }
}
