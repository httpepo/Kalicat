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
    static let spacing: CGFloat = 8
    static let leastWidth: CGFloat = 90

    let title: String
    let field: ResumeField
    let text: ResumePart<String>
    var prompt = ""
    var accepts: (String) -> Bool = { _ in true }
    @Environment(\.textScale) private var scale
    @Environment(\.propertyTitlesAreAbove) private var isTitleAbove

    static func titleWidth(at scale: CGFloat) -> CGFloat {
        104 * min(scale, 1.25)
    }

    var body: some View {
        if isTitleAbove {
            VStack(alignment: .leading, spacing: 0) {
                name
                value
                    .padding(.horizontal, -8)
            }
            .padding(.bottom, 8)
        } else {
            HStack(alignment: .top, spacing: Self.spacing) {
                name
                    .padding(.vertical, 5)
                    .frame(width: Self.titleWidth(at: scale), alignment: .leading)
                value
            }
            .frame(minHeight: 34 * scale)
        }
    }

    private var name: some View {
        Text(title)
            .lettering(.body)
            .foregroundStyle(.textSecondary)
            .accessibilityHidden(true)
    }

    private var value: some View {
        let isInUse = text.resume.focus == field
        return EditableText(
            title: title, field: field, text: text, isInUse: isInUse, prompt: prompt, fillsWidth: true,
            accepts: accepts,
        )
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .lightsUp(isInUse: isInUse)
    }
}

extension EnvironmentValues {
    @Entry var propertyTitlesAreAbove = false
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
            .background(
                isHovered || isInUse ? AnyShapeStyle(.card) : AnyShapeStyle(.clear), in: .rect(cornerRadius: radius),
            )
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
