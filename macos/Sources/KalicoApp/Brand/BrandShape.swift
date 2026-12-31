import SwiftUI

struct BrandShape: Shape {
    let drawing: Path
    let size: CGSize

    static let head = BrandShape(drawing: BrandPaths.head, size: BrandPaths.headSize)
    static let mark = BrandShape(drawing: BrandPaths.mark, size: BrandPaths.headSize)
    static let smallMark = BrandShape(drawing: BrandPaths.smallMark, size: BrandPaths.headSize)
    static let letters = BrandShape(
        drawing: BrandPaths.letters.reduce(into: Path()) { $0.addPath($1) }, size: BrandPaths.wordmarkSize,
    )
    static let wordmarkEye = {
        let (center, radius) = (BrandPaths.wordmarkEyeCenter, BrandPaths.wordmarkEyeRadius)
        return BrandShape(
            drawing: BrandPaths.wordmarkEye.offsetBy(dx: radius - center.x, dy: radius - center.y),
            size: CGSize(width: 2 * radius, height: 2 * radius),
        )
    }()

    func path(in rect: CGRect) -> Path {
        drawing.fitted(from: size, to: rect)
    }
}

struct BrandMark: View {
    private static let mostSmall: CGFloat = 32

    let width: CGFloat
    var ink: Ink?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let shape = width > Self.mostSmall ? BrandShape.mark : .smallMark
        shape
            .fill(style, style: FillStyle(eoFill: true))
            .frame(width: width, height: width * shape.size.height / shape.size.width)
            .accessibilityHidden(true)
    }

    private var style: AnyShapeStyle {
        if let ink {
            AnyShapeStyle(ink)
        } else {
            scheme == .dark ? AnyShapeStyle(.glow) : AnyShapeStyle(.wordmark)
        }
    }
}

struct Wordmark: View {
    let height: CGFloat
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let scale = height / BrandPaths.wordmarkSize.height
        let (center, radius) = (BrandPaths.wordmarkEyeCenter, BrandPaths.wordmarkEyeRadius)
        BrandShape.letters
            .fill(.wordmark, style: FillStyle(eoFill: true))
            .overlay(alignment: .topLeading) {
                BrandShape.wordmarkEye
                    .fill(scheme == .dark ? AnyShapeStyle(.glow) : AnyShapeStyle(.wordmark), style: FillStyle(eoFill: true))
                    .frame(width: 2 * radius * scale, height: 2 * radius * scale)
                    .offset(x: (center.x - radius) * scale, y: (center.y - radius) * scale)
            }
            .frame(width: BrandPaths.wordmarkSize.width * scale, height: height)
            .accessibilityElement()
            .accessibilityLabel("Kalicat")
            .accessibilityAddTraits(.isImage)
    }
}

struct AppTile: View {
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.232)
            .fill(.glow)
            .overlay { BrandMark(width: size * 0.714, ink: .onAccent) }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
