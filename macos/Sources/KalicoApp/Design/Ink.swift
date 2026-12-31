import SwiftUI

struct Ink: ShapeStyle {
    private struct Shades {
        let dark: UInt32?
        let light: UInt32?
    }

    private let shades: Shades
    private let strongShades: Shades

    fileprivate init(_ dark: UInt32?, _ light: UInt32?, strong: Ink? = nil) {
        shades = Shades(dark: dark, light: light)
        strongShades = strong?.shades ?? shades
    }

    func resolve(in environment: EnvironmentValues) -> Color {
        let shades = environment.hasMoreContrast ? strongShades : shades
        return (environment.colorScheme == .dark ? shades.dark : shades.light).map(Color.init(hex:)) ?? .clear
    }
}

extension ShapeStyle where Self == Ink {
    static var window: Ink { Ink(0x0B0A09, 0xF8F7F4) }
    static var panel: Ink { Ink(0x131210, 0xF0EEE9) }
    static var card: Ink { Ink(0x1A1816, 0xFFFFFF) }
    static var raised: Ink { Ink(0x262420, 0xE7E5DD) }
    static var line: Ink { Ink(0x2E2C27, 0xDEDCD4, strong: .lineStrong) }
    static var lineStrong: Ink { Ink(0x4D4A42, 0xAFAB9D) }

    static var title: Ink { Ink(0xFFF5BE, 0x17140A) }
    static var text: Ink { Ink(0xF0EEE8, 0x24231D) }
    static var textSecondary: Ink { Ink(0xB8B4A7, 0x555348, strong: .text) }
    static var textMuted: Ink { Ink(0x979285, 0x666356, strong: .textSecondary) }

    static var onAccent: Ink { Ink(0x17140A, 0x17140A) }
    static var onAccentMark: Ink { Ink(0xFFE572, 0xFFE572) }
    static var accentText: Ink { Ink(0xFFD400, 0x735601) }
    static var accentSoft: Ink { Ink(0x2F2504, 0xFFF2AF) }
    static var accentLine: Ink { Ink(0xAC8200, 0xAC8200) }
    static var glowEdge: Ink { Ink(nil, 0xAC8200) }

    static var danger: Ink { Ink(0xFC6857, 0xC02018) }
    static var onDanger: Ink { Ink(0x17140A, 0xFFFFFF) }
    static var dangerSoft: Ink { Ink(0x3D1712, 0xFFE4E0) }

    static var cat: Ink { Ink(0x292722, 0x17140A) }
    static var catLid: Ink { Ink(0x534F44, 0x57544A) }
    static var catDanger: Ink { Ink(0xFC6857, 0xFC6857) }
    static var eyeLid: Ink { Ink(0x534F44, 0x17140A) }
    static var shutLid: Ink { Ink(0x534F44, 0xAFAB9D) }
    static var pupil: Ink { Ink(0x0B0A09, 0x17140A) }
    static var eyeRing: Ink { Ink(nil, 0x17140A) }
    static var wordmark: Ink { Ink(0xFFE572, 0x17140A) }
}

extension Ink {
    static let monograms: [(fill: Ink, letter: Ink)] = [
        (Ink(0x3B2F05, 0xFFE572), Ink(0xFFD400, 0x413002)),
        (Ink(0x35332C, 0xEAE4CC), Ink(0xFFF5BE, 0x413002)),
        (Ink(0x4D3D08, 0xF9DC78), Ink(0xFFE572, 0x413002)),
        (Ink(0x2C2710, 0xF1E2B0), Ink(0xE3B71F, 0x5C4400)),
        (Ink(0x4B483D, 0xDAD5C3), Ink(0xFEFBE4, 0x24231D)),
    ]
}

extension Color {
    init(hex: UInt32) {
        let channel = { (shift: UInt32) in Double((hex >> shift) & 0xFF) / 255 }
        self.init(.sRGB, red: channel(16), green: channel(8), blue: channel(0))
    }
}

extension EnvironmentValues {
    @Entry var hasMoreContrast = false
    @Entry var isStill = false
    @Entry var textScale: CGFloat = 1
}
