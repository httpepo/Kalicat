import KalicoCore
import SwiftUI

struct DocumentText: View {
    let title: String
    let field: ResumeField
    let text: ResumePart<String>
    var prompt: String?
    var lettering = Lettering.body
    var weight: Font.Weight?
    var ink = Ink.text
    var fillsWidth = false
    var hasLines = false
    @Environment(\.textScale) private var scale

    var body: some View {
        let isInUse = text.resume.focus == field
        let baseline = lettering.baseline * scale
        EditableText(
            title: title, field: field, text: text, isInUse: isInUse, prompt: prompt ?? title, lettering: lettering,
            weight: weight, ink: ink, fillsWidth: fillsWidth, hasLines: hasLines,
        )
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .lightsUp(isInUse: isInUse)
        .padding(.horizontal, -6)
        .padding(.vertical, -3)
        .alignmentGuide(.firstTextBaseline) { _ in baseline }
        .hasPlace(.field(field))
    }
}

struct PropertyField: View {
    static let titleWidth: CGFloat = 104

    let title: String
    let field: ResumeField
    let text: ResumePart<String>
    var prompt = ""
    var accepts: (String) -> Bool = { _ in true }
    @Environment(\.textScale) private var scale

    var body: some View {
        let isInUse = text.resume.focus == field
        HStack(alignment: .top, spacing: 8) {
            Text(title)
                .lettering(.body)
                .foregroundStyle(.textSecondary)
                .padding(.vertical, 5)
                .frame(width: Self.titleWidth * min(scale, 1.25), alignment: .leading)
                .accessibilityHidden(true)
            EditableText(
                title: title, field: field, text: text, isInUse: isInUse, prompt: prompt, fillsWidth: true,
                accepts: accepts,
            )
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .lightsUp(isInUse: isInUse)
        }
        .frame(minHeight: 34 * scale)
    }
}

extension View {
    func lightsUp(isInUse: Bool, radius: CGFloat = 6) -> some View {
        modifier(LightsUp(isInUse: isInUse, radius: radius))
    }
}

private struct LightsUp: ViewModifier {
    let isInUse: Bool
    let radius: CGFloat
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background(isHovered || isInUse ? AnyShapeStyle(.card) : AnyShapeStyle(.clear), in: .rect(cornerRadius: radius))
            .overlay {
                if isInUse {
                    RoundedRectangle(cornerRadius: radius + 1)
                        .inset(by: -1)
                        .stroke(.accentText, lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
            .onHover { isHovered = $0 }
    }
}
