import SwiftUI

struct Glow: ShapeStyle {
    enum Phase {
        case resting
        case hovered
        case pressed
    }

    static let start = Color(hex: 0xFFE572)
    static let end = Color(hex: 0xE0641E)

    var phase = Phase.resting

    func resolve(in environment: EnvironmentValues) -> LinearGradient {
        let from: CGFloat = phase == .pressed ? -0.7 : 0
        let to: CGFloat = switch phase {
        case .hovered: 1.6
        case .resting, .pressed: environment.hasMoreContrast ? 1.5 : 1
        }
        return LinearGradient(
            colors: [Self.start, Self.end], startPoint: UnitPoint(x: from, y: from), endPoint: UnitPoint(x: to, y: to),
        )
    }

    static func color(at fraction: Double) -> Color {
        start.mix(with: end, by: fraction, in: .device)
    }
}

extension ShapeStyle where Self == Glow {
    static var glow: Glow { Glow() }

    static func glow(_ phase: Glow.Phase) -> Glow {
        Glow(phase: phase)
    }
}

struct GlowBar: View {
    let fraction: Double
    var height: CGFloat = 6

    var body: some View {
        Capsule()
            .fill(.line)
            .overlay {
                LinearGradient(colors: [Glow.start, Glow.end], startPoint: .leading, endPoint: .trailing)
                    .mask(alignment: .leading) {
                        GeometryReader { track in
                            Capsule().frame(width: track.size.width * min(max(fraction, 0), 1))
                        }
                    }
            }
            .clipShape(.capsule)
            .overlay { Capsule().strokeBorder(.glowEdge) }
            .frame(height: height)
            .accessibilityRepresentation { ProgressView(value: fraction) }
    }
}
