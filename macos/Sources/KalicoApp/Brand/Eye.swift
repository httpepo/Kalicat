import SwiftUI

enum EyeMood: Hashable {
    case working
    case searching
    case paused
    case restarting
    case elsewhere
    case failed
    case asleep
    case open(Double)
}

struct EyeColors {
    let lid: Ink
    let shutLid: Ink
    let line: Ink
    let pupil: Ink
    let danger: Ink
    var ring: Ink?

    static let free = EyeColors(
        lid: .eyeLid, shutLid: .shutLid, line: .window, pupil: .pupil, danger: .danger, ring: .eyeRing,
    )
    static let cat = EyeColors(lid: .catLid, shutLid: .catLid, line: .cat, pupil: .cat, danger: .catDanger)
    static let knob = EyeColors(
        lid: .lineStrong, shutLid: .shutLid, line: .window, pupil: .onAccent, danger: .danger,
    )
    static let onGlow = EyeColors(
        lid: .onAccent, shutLid: .onAccent, line: .onAccentMark, pupil: .onAccent, danger: .danger, ring: .onAccent,
    )
}

struct Eye: View {
    private struct Pose: Equatable {
        var opening = 1.0
        var cover = 0.0
        var pupil = 1.0
        var gaze = 0.0
        var isShut = false

        init(_ mood: EyeMood) {
            switch mood {
            case .working: break
            case .searching: pupil = 1.55
            case .paused: cover = 0.5
            case .restarting: opening = 0.48
            case .elsewhere: (gaze, pupil) = (1.3, 0.9)
            case .failed: pupil = 0.42
            case .asleep: (opening, isShut) = (0, true)
            case let .open(amount): opening = amount
            }
        }
    }

    private struct Habit: Hashable {
        let mood: EyeMood
        let isStill: Bool
        let isFollowing: Bool
    }

    let mood: EyeMood
    var colors = EyeColors.free
    var look = CGSize.zero
    var shutLine = 0.07
    @State private var glance = 0.0
    @State private var isBlinking = false
    @Environment(\.isStill) private var isStill

    var body: some View {
        let pose = Pose(mood)
        ZStack {
            Circle()
                .fill(pose.isShut ? colors.shutLid : colors.lid)
            ZStack {
                Rectangle()
                    .fill(mood == .failed ? AnyShapeStyle(colors.danger) : AnyShapeStyle(.glow))
                PupilShape(width: pose.pupil, gaze: pose.gaze + glance, look: look)
                    .fill(colors.pupil)
                    .animation(.lid(0.28), value: pose)
                    .animation(.easeOut(duration: 0.18), value: look)
            }
            .clipShape(EyeOpening(amount: isBlinking ? min(pose.opening, 0.06) : pose.opening))
            UpperLid(amount: pose.cover)
                .fill(colors.lid)
            ShutLine(width: shutLine)
                .fill(colors.line)
                .opacity(pose.isShut ? 1 : 0)
                .animation(.easeOut(duration: 0.15).delay(pose.isShut ? 0.35 : 0), value: pose.isShut)
        }
        .clipShape(.circle)
        .background {
            if let ring = colors.ring {
                Circle()
                    .fill(ring)
                    .scaleEffect(1.1)
            }
        }
        .animation(.lid(0.55), value: pose)
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
        .task(id: Habit(mood: mood, isStill: isStill, isFollowing: look != .zero)) { await live() }
    }

    private func live() async {
        withAnimation(.easeOut(duration: 0.18)) { (glance, isBlinking) = (0, false) }
        guard !isStill, look == .zero || mood == .working else { return }
        switch mood {
        case .working where look != .zero:
            await repeating {
                await wait(6.5)
                await blink()
            }
        case .working:
            await repeating {
                await wait(2)
                await look(-0.26, over: 0.36)
                await wait(2.1)
                await look(0, over: 0.36)
                await wait(0.4)
                await look(0.24, over: 0.7)
                await wait(1.9)
                await look(0, over: 0.36)
                await wait(0.5)
                await blink()
            }
        case .searching:
            await repeating {
                await look(-0.4, over: 0.58)
                await wait(0.7)
                await look(0.4, over: 0.58)
                await wait(0.76)
                await look(0, over: 0.58)
            }
        case .restarting:
            await repeating {
                await wait(1.5)
                await blink(closing: 0.6, opening: 0.7)
            }
        case .paused, .elsewhere, .failed, .asleep, .open:
            break
        }
    }

    private func repeating(_ habit: () async -> Void) async {
        while !Task.isCancelled {
            await habit()
        }
    }

    private func wait(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    private func look(_ target: Double, over seconds: Double) async {
        withAnimation(.easeInOut(duration: seconds)) { glance = target }
        await wait(seconds)
    }

    private func blink(closing: Double = 0.16, opening: Double = 0.24) async {
        withAnimation(.easeIn(duration: closing)) { isBlinking = true }
        await wait(closing)
        withAnimation(.easeOut(duration: opening)) { isBlinking = false }
        await wait(opening)
    }
}

extension Animation {
    static func lid(_ seconds: Double) -> Animation {
        .timingCurve(0.2, 0.9, 0.2, 1, duration: seconds)
    }
}

struct EyeOpening: Shape {
    var amount: Double

    var animatableData: Double {
        get { amount }
        set { amount = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path(ellipseIn: rect.insetBy(dx: 0, dy: rect.height * (1 - amount) / 2))
    }
}

struct PupilShape: Shape {
    private static let size = CGSize(width: 75, height: 200)
    private static let share = 0.375

    var width: Double
    var gaze: Double
    var look = CGSize.zero

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, CGSize.AnimatableData> {
        get { AnimatablePair(AnimatablePair(width, gaze), look.animatableData) }
        set {
            (width, gaze) = (newValue.first.first, newValue.first.second)
            look.animatableData = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let pupil = CGSize(width: rect.width * Self.share * width, height: rect.height)
        let x = rect.midX + rect.width * (Self.share * gaze + look.width) - pupil.width / 2
        return BrandPaths.pupil.fitted(
            from: Self.size, to: CGRect(origin: CGPoint(x: x, y: rect.minY + rect.height * look.height), size: pupil),
        )
    }
}

private struct UpperLid: Shape {
    var amount: Double

    var animatableData: Double {
        get { amount }
        set { amount = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * amount))
    }
}

private struct ShutLine: Shape {
    let width: Double

    func path(in rect: CGRect) -> Path {
        let at = { (x: CGFloat, y: CGFloat) in
            CGPoint(x: rect.minX + rect.width * x, y: rect.minY + rect.height * y)
        }
        return Path { path in
            path.move(to: at(-0.04, 0.47))
            path.addCurve(to: at(1.04, 0.47), control1: at(0.22, 0.77), control2: at(0.78, 0.77))
        }
        .strokedPath(StrokeStyle(lineWidth: rect.width * width, lineCap: .round))
    }
}
