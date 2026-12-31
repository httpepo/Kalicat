import KalicoCore
import SwiftUI

struct TextChip: View {
    struct Size {
        let height: CGFloat
        let margin: CGFloat
        let lettering: Lettering

        static let regular = Size(height: 24, margin: 11, lettering: .support)
        static let small = Size(height: 21, margin: 9, lettering: .detail)
    }

    let part: ItemPart<Resume.Line>
    let title: String
    let new: String
    var size = Size.regular
    @State private var isHovered = false
    @Environment(\.textScale) private var scale

    var body: some View {
        let field = ResumeField(.text, of: part.id)
        let isInUse = part.resume.focus == field
        HStack(spacing: 5) {
            if part.isSpare {
                PlusMark()
                    .foregroundStyle(.textSecondary)
            }
            EditableText(
                title: part.isSpare ? "Adicionar \(new)" : title, field: field, text: part.value.text,
                isInUse: isInUse, prompt: new, lettering: size.lettering, ink: isInUse ? .text : .textSecondary,
            )
        }
        .chipShape(part.isSpare ? .new : .outlined, height: size.height, margin: size.margin)
        .lightsUp(isInUse: isInUse, radius: size.height * scale / 2)
        .overlay(alignment: .leading) {
            if !part.isSpare {
                ChipGrip(part: part, width: size.margin, isShown: isHovered)
            }
        }
        .overlay(alignment: .trailing) {
            if !part.isSpare {
                ChipRemoval(part: part, width: size.margin, isShown: isHovered)
            }
        }
        .contentShape(.capsule)
        .onTapGesture { part.resume.focus = field }
        .onHover { isHovered = $0 }
        .hasPlace(.field(field))
    }
}

private struct ChipGrip: View {
    let part: ItemPart<Resume.Line>
    let width: CGFloat
    let isShown: Bool

    var body: some View {
        ItemHandle(part: part, isShown: isShown, size: 6)
            .frame(width: width)
    }
}

private struct ChipRemoval: View {
    let part: ItemPart<Resume.Line>
    let width: CGFloat
    let isShown: Bool

    var body: some View {
        Button("Remover \(part.item.name)", systemImage: "xmark") { part.resume.remove(part.id) }
            .labelStyle(.iconOnly)
            .symbolSize(6, .bold)
            .buttonStyle(.plain)
            .foregroundStyle(isShown ? AnyShapeStyle(.textMuted) : AnyShapeStyle(.clear))
            .frame(width: width)
            .frame(maxHeight: .infinity)
            .contentShape(.rect)
            .help("Remover (⌃⌘⌫)")
    }
}

struct SkillChip: View {
    let part: ItemPart<Resume.Skill>

    var body: some View {
        if part.isSpare, !part.isChosen {
            AddChip(title: "habilidade") { part.resume.fillIn(part.id) }
        } else {
            let skill = part.item.value
            Button(action: part.choose) {
                HStack(spacing: 6) {
                    Text(skill.name.isEmpty ? "Nova habilidade" : skill.name)
                        .lettering(.body, part.isChosen ? .semibold : .regular)
                    if let years = skill.yearsPhrase {
                        Text(years)
                            .lettering(.support)
                            .monospacedDigit()
                            .opacity(0.72)
                    }
                }
                .foregroundStyle(part.isChosen ? .accentText : .text)
                .chipShape(part.isChosen ? .missing : .plain, height: 28, margin: 12)
            }
            .buttonStyle(ChipButtonStyle())
            .movesItem(part)
            .accessibilityAddTraits(part.isChosen ? .isSelected : [])
        }
    }
}

struct AddChip: View {
    let title: String
    let add: () -> Void
    @State private var isHovered = false
    @Environment(\.textScale) private var scale

    var body: some View {
        Button(action: add) {
            HStack(spacing: 6) {
                PlusMark()
                Text(title)
                    .lettering(.body)
            }
            .foregroundStyle(isHovered ? .title : .textSecondary)
            .chipShape(.new, height: 28, margin: 13)
            .background(
                isHovered ? AnyShapeStyle(.accentSoft) : AnyShapeStyle(.clear), in: .rect(cornerRadius: 14 * scale),
            )
        }
        .buttonStyle(ChipButtonStyle())
        .onHover { isHovered = $0 }
        .accessibilityLabel("Adicionar \(title)")
    }
}

private struct PlusMark: View {
    @Environment(\.textScale) private var scale

    var body: some View {
        Image(systemName: "plus")
            .symbolSize(10, .semibold)
            .frame(width: 13 * scale)
            .accessibilityHidden(true)
    }
}

private struct ChipButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.capsule)
            .focusRing(.capsule)
    }
}
