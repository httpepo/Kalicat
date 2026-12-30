import CoreGraphics

public enum ItemDrag {
    public enum Arrangement: Sendable {
        case rows
        case line
    }

    public static func destination(
        of dragged: Int, at point: CGPoint, among frames: [CGRect], _ arrangement: Arrangement,
    ) -> Int {
        let isPast = { (index: Int) in
            let frame = frames[index]
            return switch arrangement {
            case .rows: point.y > frame.midY
            case .line: point.y > frame.maxY || (point.y >= frame.minY && point.x > frame.midX)
            }
        }
        return frames.indices.prefix(dragged).first { !isPast($0) }
            ?? frames.indices.dropFirst(dragged + 1).last(where: isPast)
            ?? dragged
    }
}
