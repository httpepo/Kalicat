import SwiftUI

struct Monogram: View {
    let name: String

    var body: some View {
        Text(name.prefix(1).uppercased())
            .font(.system(size: 13, weight: .semibold, design: .rounded))
            .foregroundStyle(.white)
            .frame(width: 26, height: 26)
            .background(Color(hue: hue, saturation: 0.5, brightness: 0.72), in: .rect(cornerRadius: 7))
            .accessibilityHidden(true)
    }

    private var hue: Double {
        let code = name.unicodeScalars.reduce(7) { $0 &* 31 &+ Int($1.value) }
        return Double(code.magnitude % 360) / 360
    }
}
