import AppKit
import SwiftUI

struct Iris: NSViewRepresentable {
    let mood: EyeMood
    let look: CGSize
    let colors: EyeColors

    func makeNSView(context _: Context) -> IrisView {
        IrisView()
    }

    func updateNSView(_ view: IrisView, context: Context) {
        let environment = context.environment
        let color = { (ink: Ink) in NSColor(ink.resolve(in: environment)).cgColor }
        view.paint = IrisView.Paint(
            pupil: color(colors.pupil), danger: color(colors.danger), reach: Glow.reach(in: environment),
        )
        view.show(mood, look: look, isStill: environment.isStill)
    }
}

final class IrisView: NSView {
    struct Paint: Equatable {
        let pupil: CGColor
        let danger: CGColor
        let reach: CGFloat
    }

    private struct Habit: Equatable {
        let mood: EyeMood
        let isFollowing: Bool
    }

    private static let shut = 0.06

    private let iris = CAGradientLayer()
    private let opening = CAShapeLayer()
    private let alarm = CALayer()
    private let glance = CALayer()
    private let pupil = CAShapeLayer()
    private var pose = EyePose(.working)
    private var look = CGSize.zero
    private var isStill = true
    private var habit: Habit?
    private var life: Task<Void, Never>?

    var paint: Paint? {
        didSet {
            guard let paint, paint != oldValue else { return }
            atOnce {
                iris.colors = [Glow.start, Glow.end].map { NSColor($0).cgColor }
                iris.startPoint = CGPoint(x: 0, y: 1)
                iris.endPoint = CGPoint(x: paint.reach, y: 1 - paint.reach)
                alarm.backgroundColor = paint.danger
                pupil.fillColor = paint.pupil
            }
        }
    }

    init() {
        super.init(frame: .zero)
        layer = CALayer()
        wantsLayer = true
        layer?.addSublayer(iris)
        iris.mask = opening
        iris.addSublayer(alarm)
        iris.addSublayer(glance)
        glance.addSublayer(pupil)
        alarm.opacity = 0
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func hitTest(_: NSPoint) -> NSView? {
        nil
    }

    override func layout() {
        super.layout()
        atOnce {
            for part in [iris, opening, alarm, glance, pupil] {
                part.bounds = bounds
                part.position = CGPoint(x: bounds.midX, y: bounds.midY)
            }
            opening.path = CGPath(ellipseIn: bounds, transform: nil)
            pupil.path = PupilShape().path(in: bounds).cgPath
            pupil.position = pupilPosition
        }
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        let scale = window?.backingScaleFactor ?? 2
        atOnce { [opening, pupil].forEach { $0.contentsScale = scale } }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        restart()
    }

    func show(_ mood: EyeMood, look: CGSize, isStill: Bool) {
        let (now, isTurning) = (EyePose(mood), look != self.look)
        (self.look, self.isStill) = (look, isStill)
        if now != pose {
            pose = now
            move(opening, "transform.scale.y", to: now.opening, over: 0.55, .lid)
            move(pupil, "transform.scale.x", to: now.pupil, over: 0.28, .lid)
            move(alarm, "opacity", to: now.isAlarmed ? 1 : 0, over: 0.28, .lid)
            move(pupil, "position", to: pupilPosition, over: 0.28, .lid)
        } else if isTurning {
            move(pupil, "position", to: pupilPosition, over: 0.18, .out)
        }
        let habit = isStill ? nil : Habit(mood: mood, isFollowing: look != .zero)
        if habit != self.habit {
            self.habit = habit
            restart()
        }
    }

    private var pupilPosition: CGPoint {
        CGPoint(
            x: bounds.midX + bounds.width * (PupilShape.share * pose.gaze + look.width),
            y: bounds.midY - bounds.height * look.height,
        )
    }

    private func restart() {
        life?.cancel()
        if opening.value(forKeyPath: "transform.scale.y") as? Double != pose.opening {
            move(opening, "transform.scale.y", to: pose.opening, over: 0.24, .out)
        }
        move(glance, "transform.translation.x", to: 0, over: 0.18, .out)
        guard let habit, window != nil else { return }
        life = Task { await live(habit) }
    }

    private func live(_ habit: Habit) async {
        switch habit.mood {
        case .working where habit.isFollowing:
            await repeating {
                await wait(6.5)
                await blink()
            }
        case .working:
            await repeating {
                await wait(2)
                await glance(-0.26, over: 0.36)
                await wait(2.1)
                await glance(0, over: 0.36)
                await wait(0.4)
                await glance(0.24, over: 0.7)
                await wait(1.9)
                await glance(0, over: 0.36)
                await wait(0.5)
                await blink()
            }
        case .searching:
            await repeating {
                await glance(-0.4, over: 0.58)
                await wait(0.7)
                await glance(0.4, over: 0.58)
                await wait(0.76)
                await glance(0, over: 0.58)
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

    private func glance(_ target: Double, over seconds: Double) async {
        guard !Task.isCancelled else { return }
        let distance = bounds.width * PupilShape.share * target
        move(glance, "transform.translation.x", to: distance, over: seconds, .inOut)
        await wait(seconds)
    }

    private func blink(closing: Double = 0.16, opening: Double = 0.24) async {
        guard !Task.isCancelled else { return }
        move(self.opening, "transform.scale.y", to: min(pose.opening, Self.shut), over: closing, .in)
        await wait(closing)
        guard !Task.isCancelled else { return }
        move(self.opening, "transform.scale.y", to: pose.opening, over: opening, .out)
        await wait(opening)
    }

    private func move(
        _ part: CALayer, _ key: String, to target: Any, over seconds: Double, _ curve: CAMediaTimingFunction,
    ) {
        let start = (part.presentation() ?? part).value(forKeyPath: key)
        atOnce { part.setValue(target, forKeyPath: key) }
        guard !isStill, window != nil else {
            part.removeAnimation(forKey: key)
            return
        }
        let motion = CABasicAnimation(keyPath: key)
        motion.fromValue = start
        motion.toValue = target
        motion.duration = seconds
        motion.timingFunction = curve
        part.add(motion, forKey: key)
    }

    private func atOnce(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}

extension CAMediaTimingFunction {
    fileprivate static var lid: CAMediaTimingFunction { CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.2, 1) }
    fileprivate static var `in`: CAMediaTimingFunction { CAMediaTimingFunction(name: .easeIn) }
    fileprivate static var out: CAMediaTimingFunction { CAMediaTimingFunction(name: .easeOut) }
    fileprivate static var inOut: CAMediaTimingFunction { CAMediaTimingFunction(name: .easeInEaseOut) }
}
