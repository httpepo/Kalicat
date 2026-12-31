import KalicoCore
import SwiftUI

struct DocumentText: View {
    private static let halo = EditableText.Halo(margins: CGSize(width: 6, height: 3))

    let title: String
    let field: ResumeField
    let text: ResumePart<String>
    var prompt: String?
    var lettering = Lettering.body
    var weight: Font.Weight?
    var ink = Ink.text
    var fillsWidth = false
    var hasLines = false
    var hasCommands = false
    @Environment(\.textScale) private var scale

    var body: some View {
        let baseline = lettering.baseline * scale
        EditableText(
            title: title, field: field, text: text, prompt: prompt ?? title, lettering: lettering, weight: weight,
            ink: ink, halo: Self.halo, fillsWidth: fillsWidth, hasLines: hasLines, hasCommands: hasCommands,
        )
        .padding(.horizontal, -Self.halo.inset.width)
        .padding(.vertical, -Self.halo.inset.height)
        .alignmentGuide(.firstTextBaseline) { _ in baseline }
    }
}

struct PropertyField: View {
    static let spacing: CGFloat = 8
    static let leastWidth: CGFloat = 90
    private static let halo = EditableText.Halo(margins: CGSize(width: 8, height: 5))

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
                    .padding(.horizontal, -Self.halo.margins.width)
            }
            .padding(.bottom, 8)
        } else {
            HStack(alignment: .top, spacing: Self.spacing) {
                name
                    .padding(.vertical, Self.halo.margins.height)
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
        EditableText(
            title: title, field: field, text: text, prompt: prompt, halo: Self.halo, fillsWidth: true,
            accepts: accepts,
        )
        .padding(-EditableText.Halo.ring)
    }
}

extension EnvironmentValues {
    @Entry var propertyTitlesAreAbove = false
}
