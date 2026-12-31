import SwiftUI

@MainActor
@Observable
final class Pointer {
    static let space = "welcome"

    private(set) var location: CGPoint?

    func follow(_ phase: HoverPhase) {
        location = switch phase {
        case let .active(location): location
        case .ended: nil
        }
    }
}

struct WatchingCat: View {
    private static let towardTheForm = CGSize(width: 0.053, height: 0)
    private static let eye = (center: UnitPoint(x: 230.0 / 460, y: 255.0 / 430), width: 214.0 / 460)

    let mood: EyeMood
    let pointer: Pointer
    @Environment(\.isStill) private var isStill

    var body: some View {
        GeometryReader { cat in
            Cat(mood: mood, look: look(from: cat.frame(in: .named(Pointer.space))), shutLine: 0.03)
        }
        .aspectRatio(BrandPaths.headSize, contentMode: .fit)
    }

    private func look(from cat: CGRect) -> CGSize {
        guard !isStill, let pointer = pointer.location else { return Self.towardTheForm }
        let x = pointer.x - cat.minX - cat.width * Self.eye.center.x
        let y = pointer.y - cat.minY - cat.height * Self.eye.center.y
        let distance = max(hypot(x, y), 1)
        let force = min(1, distance / (cat.width * Self.eye.width * 1.1))
        return CGSize(width: x / distance * force * 0.17, height: y / distance * force * 0.05)
    }
}
