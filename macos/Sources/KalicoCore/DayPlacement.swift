import Foundation

public enum DayPlacement {
    public struct Label: Equatable, Sendable {
        public let fraction: Double
        public let length: CGFloat

        public init(fraction: Double, length: CGFloat) {
            self.fraction = fraction
            self.length = length
        }
    }

    public static func start(of length: CGFloat, around center: CGFloat, in limits: ClosedRange<CGFloat>) -> CGFloat {
        max(min(center - length / 2, limits.upperBound - length), limits.lowerBound)
    }

    public static func start(of label: Label, in width: CGFloat) -> CGFloat {
        start(of: label.length, around: width * label.fraction, in: 0...width)
    }

    public static func hasRoom(_ hour: Label, beside now: Label, in width: CGFloat, gap: CGFloat) -> Bool {
        let (hourStart, nowStart) = (start(of: hour, in: width), start(of: now, in: width))
        return hourStart + hour.length + gap <= nowStart || nowStart + now.length + gap <= hourStart
    }

    public static func seat(
        _ size: CGSize, around center: CGFloat, in limits: ClosedRange<CGFloat>, floor: CGFloat,
        clearOf texts: [CGRect], gap: CGFloat,
    ) -> CGRect {
        let x = start(of: size.width, around: center, in: limits)
        let above = texts.filter { $0.maxX + gap > x && $0.minX - gap < x + size.width }
        let top = above.map { $0.maxY + gap }.reduce(floor - size.height, max)
        return CGRect(origin: CGPoint(x: x, y: top), size: size)
    }
}
