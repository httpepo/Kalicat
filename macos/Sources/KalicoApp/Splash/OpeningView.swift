import KalicoCore
import SwiftUI

struct OpeningView: View {
    private static let stillStay = Duration.seconds(0.8)

    let isReady: Bool
    let finish: () -> Void
    @State private var start = Date.now
    @State private var readyAt: Double?
    @Environment(\.isStill) private var isStill

    var body: some View {
        Button(action: finish) {
            film
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.window)
                .environment(\.colorScheme, .dark)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.cancelAction)
        .accessibilityLabel("Abrindo o Kalicat")
        .accessibilityHint("Pula a abertura")
        .accessibilityAddTraits(.isModal)
        .onChange(of: isReady, initial: true) {
            if isReady {
                readyAt = Date.now.timeIntervalSince(start)
            }
        }
        .task(id: isStill && isReady) {
            if isStill, isReady, (try? await Task.sleep(for: Self.stillStay)) != nil {
                finish()
            }
        }
    }

    private var film: some View {
        let clock = OpeningClock(readyAt: readyAt)
        return TimelineView(.animation(paused: isStill)) { moment in
            let second = moment.date.timeIntervalSince(start)
            OpeningStage(frame: OpeningFilm.frame(at: isStill ? OpeningClock.end : clock.filmTime(at: second)))
                .onChange(of: clock.isOver(at: second)) { _, isOver in
                    if isOver, !isStill {
                        finish()
                    }
                }
        }
    }
}

private struct OpeningStage: View {
    private static let size: CGFloat = 900
    private static let headScale = 150.0 / 107
    private static let headEye = CGPoint(x: 230, y: 255)

    let frame: OpeningFilm.Frame
    @Environment(\.self) private var environment

    var body: some View {
        Canvas { context, size in
            let unit = min(size.width, size.height) / Self.size
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: unit, y: unit)
            drawHead(context)
            drawLetters(context)
            drawEye(context)
        }
        .overlay(alignment: .bottom) {
            Text("Abrindo o Kalicat")
                .lettering(.reading)
                .foregroundStyle(.textSecondary)
                .opacity(frame.text)
                .padding(.bottom, 46)
        }
    }

    private func drawHead(_ context: GraphicsContext) {
        var context = context
        context.opacity = frame.head
        context.translateBy(x: 0, y: OpeningFilm.eyeRest)
        context.scaleBy(x: Self.headScale, y: Self.headScale)
        context.translateBy(x: -Self.headEye.x, y: -Self.headEye.y)
        context.fill(BrandPaths.head, with: .style(.cat))
        let radius: CGFloat = 107
        let lid = CGRect(x: Self.headEye.x - radius, y: Self.headEye.y - radius, width: 2 * radius, height: 2 * radius)
        context.fill(Path(ellipseIn: lid), with: .style(.catLid))
    }

    private func drawLetters(_ context: GraphicsContext) {
        let scale = OpeningFilm.wordmarkWidth / BrandPaths.wordmarkSize.width
        for (letter, motion) in zip(BrandPaths.letters, frame.letters) where motion.opacity > 0 {
            var context = context
            context.opacity = motion.opacity
            context.scaleBy(x: scale, y: scale)
            context.translateBy(
                x: -BrandPaths.wordmarkSize.width / 2, y: -BrandPaths.wordmarkSize.height / 2 + motion.offset,
            )
            context.fill(letter, with: .style(.wordmark), style: FillStyle(eoFill: true))
        }
    }

    private func drawEye(_ context: GraphicsContext) {
        var context = context
        context.translateBy(x: frame.eyeOffset.x, y: frame.eyeOffset.y)
        context.scaleBy(x: frame.eyeScale, y: frame.eyeScale)
        let radius = OpeningFilm.eyeDiameter / 2
        let eye = CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius)
        let opening = eye.insetBy(dx: radius * (1 - frame.iris.width), dy: radius * (1 - frame.iris.height))
        context.clip(to: Path(ellipseIn: opening))
        context.fill(
            Path(eye),
            with: .linearGradient(
                Gradient(colors: [Glow.start, Glow.end]), startPoint: eye.origin,
                endPoint: CGPoint(x: eye.maxX, y: eye.maxY),
            ),
        )
        let dark = Ink.window.resolve(in: environment).mix(with: Ink.cat.resolve(in: environment), by: frame.light)
        context.fill(PupilShape(width: frame.pupil, gaze: frame.gaze).path(in: eye), with: .color(dark))
    }
}
