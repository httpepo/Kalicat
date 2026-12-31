import KalicoCore
import SwiftUI

struct EntryBlock<Value: ItemValue, Content: View>: View {
    private static var margin: CGFloat { 16 }

    let part: ItemPart<Value>
    let new: String
    let padding: CGFloat
    @ViewBuilder let content: Content
    @State private var isHovered = false

    var body: some View {
        if part.isSpare, !part.isChosen {
            AddButton(new: new, isAlone: part.isAlone) { part.resume.fillIn(part.id) }
                .padding(.top, part.isAlone ? padding : 2)
        } else {
            let shape = RoundedRectangle(cornerRadius: 14)
            VStack(alignment: .leading, spacing: 0) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Self.margin)
                .padding(.vertical, padding)
                .background(isHovered || part.isChosen ? AnyShapeStyle(.panel) : AnyShapeStyle(.clear), in: shape)
                .overlay { shape.strokeBorder(part.isChosen ? AnyShapeStyle(.line) : AnyShapeStyle(.clear)) }
                .overlay(alignment: .topLeading) {
                    if !part.isSpare {
                        ItemHandle(part: part, isShown: isHovered)
                            .frame(width: Self.margin, height: 22)
                            .padding(.top, padding)
                    }
                }
                .contentShape(shape)
                .onTapGesture { part.resume.choose(part.id) }
                .onHover { isHovered = $0 }
                .padding(.horizontal, -Self.margin)
        }
    }
}

private struct AddButton: View {
    let new: String
    let isAlone: Bool
    let add: () -> Void

    var body: some View {
        if isAlone {
            AddChip(title: new, add: add)
        } else {
            Button("Adicionar \(new)", systemImage: "plus", action: add)
                .buttonStyle(.pill(.quiet, .small))
                .padding(.leading, -11)
        }
    }
}

struct EntryHeader<Value: ItemValue, Ending: View>: View {
    let part: ItemPart<Value>
    let name: String
    let detail: String
    let key: ResumeField.Key
    let detailText: ResumePart<String>
    var lettering = Lettering.long
    var height: CGFloat = 0
    @ViewBuilder let ending: Ending
    @Environment(\.textScale) private var scale

    var body: some View {
        FlowLayout(spacing: 10, lineSpacing: 2, alignment: .firstTextBaseline) {
            DocumentText(
                title: name, field: ResumeField(.text, of: part.id), text: part.value.text, lettering: lettering,
                weight: .semibold, ink: .title,
            )
            if part.isChosen || !detailText.value.isEmpty {
                DocumentText(
                    title: detail, field: ResumeField(key, of: part.id), text: detailText, lettering: .long,
                    ink: .textSecondary,
                )
            }
            ending
        }
        .frame(maxWidth: .infinity, minHeight: height * scale, alignment: .topLeading)
    }
}

extension EntryHeader where Ending == EmptyView {
    init(
        part: ItemPart<Value>, name: String, detail: String, key: ResumeField.Key, detailText: ResumePart<String>,
    ) {
        self.init(part: part, name: name, detail: detail, key: key, detailText: detailText) { EmptyView() }
    }
}

struct PeriodButton<Value: ItemValue>: View {
    let part: ItemPart<Value>
    let period: String?
    @Environment(\.textScale) private var scale

    var body: some View {
        if let period {
            let baseline = Lettering.support.baseline * scale
            Button(period) { part.resume.focus = ResumeField(.start, of: part.id, in: .properties) }
                .buttonStyle(.plain)
                .lettering(.support)
                .monospacedDigit()
                .foregroundStyle(.textMuted)
                .alignmentGuide(.firstTextBaseline) { _ in baseline }
                .accessibilityLabel("Período, \(period)")
                .layoutValue(key: FlowLayout.EndsTheLine.self, value: true)
        }
    }
}

struct PeriodLine<Value: ItemValue>: View {
    let part: ItemPart<Value>
    let period: String?

    var body: some View {
        if let period {
            Button(period) { part.resume.focus = ResumeField(.start, of: part.id, in: .properties) }
                .buttonStyle(.plain)
                .lettering(.body)
                .foregroundStyle(.textSecondary)
                .accessibilityLabel("Período, \(period)")
                .padding(.top, 2)
        }
    }
}

struct BulletRow: View {
    let part: ItemPart<Resume.Bullet>
    @State private var isHovered = false

    var body: some View {
        let field = ResumeField(.text, of: part.id)
        let used = part.resume.focus?.item
        let isInUse = used == part.id || part.item.value.skills.contains { $0.id == used }
        if part.isSpare, !isInUse {
            Button("Adicionar item", systemImage: "plus") { part.resume.focus = field }
                .buttonStyle(.pill(.quiet, .small))
                .padding(.leading, 10)
                .padding(.top, -2)
        } else {
            HStack(alignment: .top, spacing: 10) {
                Text("•")
                    .lettering(.long)
                    .foregroundStyle(isHovered && !part.isSpare ? AnyShapeStyle(.clear) : AnyShapeStyle(.textMuted))
                    .accessibilityHidden(true)
                    .overlay {
                        if !part.isSpare {
                            ItemHandle(part: part, isShown: isHovered)
                                .frame(width: 16, height: 22)
                        }
                    }
                VStack(alignment: .leading, spacing: 6) {
                    DocumentText(
                        title: "O que você fez", field: field, text: part.value.text,
                        prompt: "Escreva o que você fez", lettering: .long, fillsWidth: true,
                    )
                    if part.isChosen, isInUse || part.item.value.skills.count > 1 {
                        ItemList(
                            list: part.value.skills, layout: FlowLayout(spacing: 5, lineSpacing: 5),
                            arrangement: .line, hasSpare: isInUse,
                        ) { skill in
                            TextChip(part: skill, title: "Habilidade", new: "habilidade", size: .small)
                        }
                    }
                }
                RemoveButton(part: part, isShown: !part.isSpare && (part.isChosen || isHovered))
            }
            .onHover { isHovered = $0 }
        }
    }
}

struct LineRow: View {
    let part: ItemPart<Resume.Line>
    let title: String
    let new: String
    @State private var isHovered = false

    var body: some View {
        let field = ResumeField(.text, of: part.id)
        let isInUse = part.resume.focus == field
        if part.isSpare, !isInUse {
            AddButton(new: new, isAlone: part.isAlone) { part.resume.focus = field }
        } else {
            HStack(alignment: .top, spacing: 10) {
                DocumentText(
                    title: title, field: field, text: part.value.text, lettering: .long, weight: .semibold,
                    ink: .title, fillsWidth: true,
                )
                RemoveButton(part: part, isShown: !part.isSpare && (isInUse || isHovered))
            }
            .overlay(alignment: .topLeading) {
                if !part.isSpare {
                    ItemHandle(part: part, isShown: isHovered)
                        .frame(width: 16, height: 22)
                        .offset(x: -20)
                }
            }
            .contentShape(.rect)
            .onHover { isHovered = $0 }
        }
    }
}
