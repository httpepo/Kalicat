import AppKit
import Observation

@MainActor
@Observable
final class Preferences {
    enum Theme: String, CaseIterable {
        case dark
        case light
        case system

        var appearance: NSAppearance? {
            switch self {
            case .dark: NSAppearance(named: .darkAqua)
            case .light: NSAppearance(named: .aqua)
            case .system: nil
            }
        }
    }

    private enum Key: String {
        case theme
        case textSize
        case moreContrast
        case lessMotion
    }

    static let textSizes = [90, 100, 110, 125, 150]
    private static let usualTextSize = 100

    var theme: Theme {
        didSet {
            save(theme.rawValue, .theme)
            applyTheme()
        }
    }

    var textSize: Int {
        didSet { save(textSize, .textSize) }
    }

    var hasMoreContrast: Bool {
        didSet { save(hasMoreContrast, .moreContrast) }
    }

    var hasLessMotion: Bool {
        didSet { save(hasLessMotion, .lessMotion) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        theme = defaults.string(forKey: Key.theme.rawValue).flatMap(Theme.init) ?? .dark
        let size = defaults.integer(forKey: Key.textSize.rawValue)
        textSize = Self.textSizes.contains(size) ? size : Self.usualTextSize
        hasMoreContrast = defaults.bool(forKey: Key.moreContrast.rawValue)
        hasLessMotion = defaults.bool(forKey: Key.lessMotion.rawValue)
        applyTheme()
    }

    var smallerText: Int? {
        Self.textSizes.last { $0 < textSize }
    }

    var largerText: Int? {
        Self.textSizes.first { $0 > textSize }
    }

    var hasUsualTextSize: Bool {
        textSize == Self.usualTextSize
    }

    func useUsualTextSize() {
        textSize = Self.usualTextSize
    }

    private func applyTheme() {
        NSApplication.shared.appearance = theme.appearance
    }

    private func save(_ value: Any, _ key: Key) {
        defaults.set(value, forKey: key.rawValue)
    }
}
