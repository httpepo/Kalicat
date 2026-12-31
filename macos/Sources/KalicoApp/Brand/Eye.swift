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

struct EyePose: Equatable {
    var opening = 1.0
    var cover = 0.0
    var pupil = 1.0
    var gaze = 0.0
    var isAlarmed = false
    var isShut = false

    init(_ mood: EyeMood) {
        switch mood {
        case .working: break
        case .searching: pupil = 1.55
        case .paused: cover = 0.5
        case .restarting: opening = 0.48
        case .elsewhere: (gaze, pupil) = (1.3, 0.9)
        case .failed: (pupil, isAlarmed) = (0.42, true)
        case .asleep: (opening, isShut) = (0, true)
        case let .open(amount): opening = amount
        }
    }
}

struct Eye: View {
    let mood: EyeMood
    var colors = EyeColors.free
    var look = CGSize.zero
    var shutLine = 0.07

    var body: some View {
        let pose = EyePose(mood)
        ZStack {
            Circle()
                .fill(pose.isShut ? colors.shutLid : colors.lid)
            Iris(mood: mood, look: look, colors: colors)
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
    }
}

extension Animation {
    static func lid(_ seconds: Double) -> Animation {
        .timingCurve(0.2, 0.9, 0.2, 1, duration: seconds)
    }
}

struct PupilShape: Shape {
    static let share = 0.375
    private static let size = CGSize(width: 75, height: 200)

    var width = 1.0
    var gaze = 0.0

    func path(in rect: CGRect) -> Path {
        let pupil = CGSize(width: rect.width * Self.share * width, height: rect.height)
        let x = rect.midX + rect.width * Self.share * gaze - pupil.width / 2
        return BrandPaths.pupil.fitted(
            from: Self.size, to: CGRect(origin: CGPoint(x: x, y: rect.minY), size: pupil),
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
