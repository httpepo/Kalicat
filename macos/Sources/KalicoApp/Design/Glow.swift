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
        case .resting, .pressed: Self.reach(in: environment)
        }
        return LinearGradient(
            colors: [Self.start, Self.end], startPoint: UnitPoint(x: from, y: from), endPoint: UnitPoint(x: to, y: to),
        )
    }

    static func reach(in environment: EnvironmentValues) -> CGFloat {
        environment.hasMoreContrast ? 1.5 : 1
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
    var trackHeight: CGFloat?

    var body: some View {
        Capsule()
            .fill(.line)
            .frame(height: trackHeight ?? height)
            .frame(height: height)
            .overlay {
                GeometryReader { track in
                    let done = track.size.width * min(max(fraction, 0), 1)
                    LinearGradient(colors: [Glow.start, Glow.end], startPoint: .leading, endPoint: .trailing)
                        .mask(alignment: .leading) { Capsule().frame(width: done) }
                    Capsule()
                        .strokeBorder(.glowEdge)
                        .frame(width: done)
                }
            }
            .accessibilityRepresentation { ProgressView(value: fraction) }
    }
}
