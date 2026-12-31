import SwiftUI

struct Cat: View {
    private static let eye = CGRect(x: 123.0 / 460, y: 148.0 / 430, width: 214.0 / 460, height: 214.0 / 430)

    let mood: EyeMood
    var look = CGSize.zero
    var shutLine = 0.07

    var body: some View {
        BrandShape.head
            .fill(.cat)
            .overlay {
                GeometryReader { head in
                    Eye(mood: mood, colors: .cat, look: look, shutLine: shutLine)
                        .frame(width: head.size.width * Self.eye.width, height: head.size.height * Self.eye.height)
                        .offset(x: head.size.width * Self.eye.minX, y: head.size.height * Self.eye.minY)
                }
            }
            .aspectRatio(BrandPaths.headSize, contentMode: .fit)
            .accessibilityHidden(true)
    }
}
