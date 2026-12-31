import SwiftUI

struct Monogram: View {
    let name: String
    var size: CGFloat = 26
    var isOnGlow = false
    @Environment(\.textScale) private var scale

    var body: some View {
        let inks = isOnGlow ? (fill: Ink.onAccent, letter: Ink.onAccentMark) : Ink.monograms[place]
        let size = size * scale
        Text(name.prefix(1).uppercased())
            .font(.system(size: size / 2, weight: .bold, design: .rounded))
            .foregroundStyle(inks.letter)
            .frame(width: size, height: size)
            .background(inks.fill, in: .rect(cornerRadius: size * 0.27))
            .accessibilityHidden(true)
    }

    private var place: Int {
        let code = name.unicodeScalars.reduce(into: UInt32(7)) { $0 = $0 &* 31 &+ $1.value }
        return Int(code) % Ink.monograms.count
    }
}
