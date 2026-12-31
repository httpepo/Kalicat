import SwiftUI

struct OpeningFilm {
    struct Frame {
        let eyeOffset: CGPoint
        let eyeScale: Double
        let iris: CGSize
        let gaze: Double
        let pupil: Double
        let light: Double
        let head: Double
        let text: Double
        let letters: [(offset: Double, opacity: Double)]
    }

    static let wordmarkWidth: CGFloat = 620
    static let eyeDiameter: CGFloat = 300
    static let eyeRest: CGFloat = 40

    private static let scale = wordmarkWidth / BrandPaths.wordmarkSize.width
    private static let dot = CGPoint(
        x: BrandPaths.wordmarkEyeCenter.x * scale - wordmarkWidth / 2,
        y: (BrandPaths.wordmarkEyeCenter.y - BrandPaths.wordmarkSize.height / 2) * scale,
    )
    private static let dotScale = 2 * BrandPaths.wordmarkEyeRadius * scale / eyeDiameter

    private static let loose = UnitCurve.bezier(
        startControlPoint: UnitPoint(x: 0.2, y: 0.9), endControlPoint: UnitPoint(x: 0.2, y: 1),
    )
    private static let travel = UnitCurve.bezier(
        startControlPoint: UnitPoint(x: 0.65, y: 0), endControlPoint: UnitPoint(x: 0.2, y: 1),
    )
    private static let snap = UnitCurve.bezier(
        startControlPoint: UnitPoint(x: 0.3, y: 0), endControlPoint: UnitPoint(x: 0.1, y: 1),
    )

    private static let flight = Track(0, (3.65, 0, .linear), (4.42, 1, travel))
    private static let irisWidth = Track(0, (0.1, 0, .linear), (0.36, 1, loose))
    private static let irisHeight = Track(
        0.016, (0.1, 0.016, .linear), (0.36, 0.024, loose), (0.88, 1, snap), (3.09, 1, .linear), (3.2, 0.04, .linear),
        (3.36, 1, .linear),
    )
    private static let gaze = Track(
        0, (1.7, 0, .linear), (1.82, -0.3, snap), (2.27, -0.3, .linear), (2.42, 0.3, snap), (2.87, 0.3, .linear),
        (2.99, 0, snap),
    )
    private static let pupil = Track(0, (0.3, 0, .linear), (0.72, 1.65, loose), (1.3, 1, travel))
    private static let light = Track(0, (0.72, 0, .linear), (1.3, 1, .linear), (3.65, 1, .linear), (4, 0, .linear))
    private static let head = Track(0, (0.7, 0, .linear), (1.35, 1, .linear), (3.6, 1, .linear), (3.95, 0, .linear))
    private static let text = Track(0, (1.4, 0, .linear), (1.7, 1, .linear), (3.4, 1, .linear), (3.6, 0, .linear))
    private static let letters = [0.18, 0.12, 0.06, 0, 0.06, 0.12, 0.18].map { delay in
        Track(0, (4.04 + delay, 0, .linear), (4.52 + delay, 1, loose))
    }

    static func frame(at time: Double) -> Frame {
        let flown = flight.value(at: time)
        return Frame(
            eyeOffset: CGPoint(x: dot.x * flown, y: eyeRest + (dot.y - eyeRest) * flown),
            eyeScale: 1 + (dotScale - 1) * flown,
            iris: CGSize(width: irisWidth.value(at: time), height: irisHeight.value(at: time)),
            gaze: gaze.value(at: time), pupil: pupil.value(at: time), light: light.value(at: time),
            head: head.value(at: time), text: text.value(at: time),
            letters: letters.map { letter in
                let shown = letter.value(at: time)
                return (offset: 44 * (1 - shown), opacity: shown)
            },
        )
    }
}

private struct Track {
    private let keys: [(time: Double, value: Double, curve: UnitCurve)]

    init(_ first: Double, _ others: (time: Double, value: Double, curve: UnitCurve)...) {
        keys = [(time: 0, value: first, curve: .linear)] + others
    }

    func value(at time: Double) -> Double {
        guard let next = keys.firstIndex(where: { $0.time > time }) else { return keys[keys.count - 1].value }
        let (from, to) = (keys[next - 1], keys[next])
        let progress = to.curve.value(at: (time - from.time) / (to.time - from.time))
        return from.value + (to.value - from.value) * progress
    }
}
