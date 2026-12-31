import AppKit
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
                title: part.isSpare ? "Adicionar \(new)" : title, field: field, text: part.value.text, prompt: new,
                lettering: size.lettering, ink: isInUse ? .text : .textSecondary, hasCommands: !part.isSpare,
            )
        }
        .chipShape(part.isSpare ? .new : .outlined, height: size.height, margin: size.margin)
        .background(isHovered || isInUse ? AnyShapeStyle(.card) : AnyShapeStyle(.clear), in: shape)
        .overlay {
            if isInUse {
                shape.inset(by: -1).stroke(.accentText, lineWidth: 2)
            }
        }
        .overlay(alignment: .leading) {
            ItemHandle(part: part, isShown: isHovered && !part.isSpare, size: 6)
                .frame(width: size.margin)
        }
        .overlay(alignment: .trailing) {
            if isHovered, !part.isSpare {
                ChipRemoval(part: part, width: size.margin)
            }
        }
        .contentShape(shape)
        .onTapGesture { part.resume.focus = field }
        .onHover { isHovered = $0 }
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: size.height * scale / 2)
    }
}

private struct ChipRemoval: View {
    let part: ItemPart<Resume.Line>
    let width: CGFloat

    var body: some View {
        Button("Remover \(part.item.name)", systemImage: "xmark") {
            if !NSApplication.shared.isSecondClick {
                part.resume.remove(part.id)
            }
        }
            .labelStyle(.iconOnly)
            .symbolSize(6, .bold)
            .buttonStyle(.plain)
            .foregroundStyle(.textMuted)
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
            let name = ResumeField(.text, of: part.id, in: .properties)
            AddChip(title: "habilidade", field: name, resume: part.resume)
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
            .hasItemMenu(part)
            .accessibilityAddTraits(part.isChosen ? .isSelected : [])
            .accessibilityActions {
                ForEach(ItemCommand.allCases, id: \.self) { command in
                    Button(command.title) { command.perform(on: part.id, in: part.resume) }
                }
            }
        }
    }
}

struct AddChip: View {
    let title: String
    let field: ResumeField
    let resume: ResumeModel
    @State private var isHovered = false
    @Environment(\.textScale) private var scale

    var body: some View {
        Button {
            resume.focus = field
        } label: {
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
        .takesTab(toFill: field, in: resume)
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

private struct ChipButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        FirstClickButton(configuration: configuration)
            .buttonStyle(ChipLook())
            .focusRing(.capsule)
    }
}

private struct ChipLook: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.capsule)
    }
}
