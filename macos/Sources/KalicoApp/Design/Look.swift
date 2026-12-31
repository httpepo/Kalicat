import AppKit
import SwiftUI

extension View {
    func look(_ preferences: Preferences) -> some View {
        modifier(Look(preferences: preferences))
    }
}

private struct Look: ViewModifier {
    let preferences: Preferences
    @State private var isVisible = true
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let isStill = preferences.hasLessMotion || reduceMotion || !isVisible
        content
            .environment(\.hasMoreContrast, preferences.hasMoreContrast || contrast == .increased)
            .environment(\.isStill, isStill)
            .environment(\.textScale, CGFloat(preferences.textSize) / 100)
            .environment(preferences)
            .environment(\.locale, Locale(identifier: "pt_BR"))
            .tint(Ink.accentText)
            .onReceive(
                NotificationCenter.default.publisher(for: NSApplication.didChangeOcclusionStateNotification),
            ) { _ in isVisible = NSApplication.shared.occlusionState.contains(.visible) }
            .transaction { change in
                if isStill {
                    change.animation = nil
                }
            }
    }
}
