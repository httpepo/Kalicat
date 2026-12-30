import KalicoCore
import SwiftUI

struct ItemWords {
    let title: String
    let new: String
}

struct ItemRows<Value: ItemValue, Accessory: View, Detail: View>: View {
    let words: ItemWords
    let list: ResumePart<[Item<Value>]>
    var open: ItemID?
    @ViewBuilder let accessory: (ItemID, ResumePart<Value>) -> Accessory
    @ViewBuilder let detail: (ItemID, ResumePart<Value>) -> Detail
    @State private var frames = ItemFrames()

    var body: some View {
        RowLayout {
            ForEach(list.value) { item in
                VStack(spacing: 0) {
                    ItemRow(
                        words: words, item: item, list: list.path, isOpen: item.id == open,
                        isSpare: item.id == list.value.last?.id && list.resume.isSpare(item), resume: list.resume,
                        frames: frames, accessory: accessory, detail: detail,
                    )
                    .padding(.vertical, 8)
                    if item.id != list.value.last?.id {
                        Divider()
                    }
                }
            }
        }
        .padding(.vertical, -8)
    }
}

extension ItemRows where Accessory == EmptyView, Detail == EmptyView {
    init(words: ItemWords, list: ResumePart<[Item<Value>]>) {
        self.init(words: words, list: list, accessory: { _, _ in }, detail: { _, _ in })
    }
}

private struct ItemRow<Value: ItemValue, Accessory: View, Detail: View>: View, @MainActor Equatable {
    let words: ItemWords
    let item: Item<Value>
    let list: WritableKeyPath<Resume, [Item<Value>]>
    let isOpen: Bool
    let isSpare: Bool
    let resume: ResumeModel
    let frames: ItemFrames
    let accessory: (ItemID, ResumePart<Value>) -> Accessory
    let detail: (ItemID, ResumePart<Value>) -> Detail

    static func == (one: Self, other: Self) -> Bool {
        one.item == other.item && one.isOpen == other.isOpen && one.isSpare == other.isSpare && one.list == other.list
    }

    var body: some View {
        let part = ResumePart(resume: resume, path: list.appending(path: \.[id: item.id]), value: item.value)
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            ItemHandle(item: item, list: list, isSpare: isSpare, arrangement: .rows, frames: frames)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    ItemText(words: words, item: item.id, isSpare: isSpare, text: part.text)
                    if !isSpare {
                        accessory(item.id, part)
                    }
                }
                if !isSpare {
                    detail(item.id, part)
                }
            }
            if !isSpare {
                RemoveButton(item: item, symbol: "minus.circle")
            }
        }
        .padding(.vertical, 2)
        .background {
            if isOpen {
                RoundedRectangle(cornerRadius: 6)
                    .fill(.tint.opacity(0.14))
                    .padding(.horizontal, -6)
                    .padding(.vertical, -4)
            }
        }
        .contentShape(.rect)
        .movable(item.id, isSpare: isSpare, frames: frames)
    }
}

struct ItemTokens: View, @MainActor Equatable {
    let words: ItemWords
    let list: ResumePart<[Item<Resume.Line>]>
    @State private var frames = ItemFrames()

    static func == (one: Self, other: Self) -> Bool {
        one.list == other.list
    }

    var body: some View {
        FlowLayout {
            ForEach(list.value) { item in
                let isSpare = item.id == list.value.last?.id && list.resume.isSpare(item)
                HStack(spacing: 5) {
                    ItemHandle(item: item, list: list.path, isSpare: isSpare, arrangement: .line, frames: frames)
                        .imageScale(.small)
                    ItemText(words: words, item: item.id, isSpare: isSpare, text: list[item: item.id].text)
                    if !isSpare {
                        RemoveButton(item: item, symbol: "xmark")
                            .imageScale(.small)
                    }
                }
                .font(.callout)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.quaternary.opacity(isSpare ? 0.4 : 1), in: .rect(cornerRadius: 11))
                .movable(item.id, isSpare: isSpare, frames: frames)
            }
        }
    }
}

private struct ItemText: View {
    let words: ItemWords
    let item: ItemID
    let isSpare: Bool
    let text: ResumePart<String>

    var body: some View {
        let title = isSpare ? words.new : words.title
        TextField(title, text: text.binding, prompt: Text(title), axis: .vertical)
            .labelsHidden()
            .textFieldStyle(.plain)
            .multilineTextAlignment(.leading)
            .onSubmit { text.resume.continueAfter(item) }
            .followsFocus(ResumeField(.text, of: item))
    }
}

final class ItemFrames {
    private var frames: [ItemID: CGRect] = [:]

    subscript(item: ItemID) -> CGRect? {
        get { frames[item] }
        set { frames[item] = newValue }
    }
}

private struct ItemHandle<Value: ItemValue>: View {
    let item: Item<Value>
    let list: WritableKeyPath<Resume, [Item<Value>]>
    let isSpare: Bool
    let arrangement: ItemDrag.Arrangement
    let frames: ItemFrames
    @Environment(ResumeModel.self) private var resume

    var body: some View {
        if isSpare {
            Image(systemName: "plus")
                .foregroundStyle(.secondary)
                .frame(width: 14, height: 18)
                .accessibilityHidden(true)
        } else {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .frame(width: 14, height: 18)
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global).onChanged(drag))
                .pointerStyle(.grabIdle)
                .help("Arraste para mudar a ordem, ou use ⌃⌘↑ e ⌃⌘↓")
                .accessibilityLabel("Mover \(item.name)")
                .accessibilityAction(named: "Mover para cima") { resume.move(item.id, by: -1) }
                .accessibilityAction(named: "Mover para baixo") { resume.move(item.id, by: 1) }
        }
    }

    private func drag(_ drag: DragGesture.Value) {
        let others = resume.draft[keyPath: list].dropLast().map(\.id)
        guard let index = others.firstIndex(of: item.id) else { return }
        let places = others.compactMap { frames[$0] }
        guard places.count == others.count else { return }
        let target = ItemDrag.destination(of: index, at: drag.location, among: places, arrangement)
        if target != index {
            withAnimation(.snappy(duration: 0.2)) { resume.move(item.id, to: target) }
        }
    }
}

private struct RemoveButton<Value: ItemValue>: View {
    let item: Item<Value>
    let symbol: String
    @Environment(ResumeModel.self) private var resume

    var body: some View {
        Button {
            resume.remove(item.id)
        } label: {
            Label("Remover \(item.name)", systemImage: symbol)
                .labelStyle(.iconOnly)
                .frame(width: 16, height: 18)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .help("Remover (⌃⌘⌫)")
    }
}

private struct ItemMenu: View {
    let resume: ResumeModel
    let item: ItemID

    var body: some View {
        Button("Mover para cima") { resume.move(item, by: -1) }
            .keyboardShortcut(.moveUp)
        Button("Mover para baixo") { resume.move(item, by: 1) }
            .keyboardShortcut(.moveDown)
        Button("Remover", role: .destructive) { resume.remove(item) }
            .keyboardShortcut(.delete, modifiers: [.control, .command])
    }
}

private struct Movable: ViewModifier {
    let item: ItemID
    let isSpare: Bool
    let frames: ItemFrames
    @Environment(ResumeModel.self) private var resume

    func body(content: Content) -> some View {
        content
            .contextMenu {
                if !isSpare {
                    ItemMenu(resume: resume, item: item)
                }
            }
            .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }, action: { frames[item] = $0 })
    }
}

extension View {
    fileprivate func movable(_ item: ItemID, isSpare: Bool, frames: ItemFrames) -> some View {
        modifier(Movable(item: item, isSpare: isSpare, frames: frames))
    }
}

struct FocusedItemCommands: View {
    let resume: ResumeModel

    var body: some View {
        Group {
            Button("Mover para cima") { resume.moveFocusedItem(by: -1) }
                .keyboardShortcut(.moveUp)
            Button("Mover para baixo") { resume.moveFocusedItem(by: 1) }
                .keyboardShortcut(.moveDown)
            Button("Remover") { resume.removeFocusedItem() }
                .keyboardShortcut("\u{7F}", modifiers: [.control, .command])
        }
        .hidden()
    }
}

extension KeyboardShortcut {
    fileprivate static let moveUp = KeyboardShortcut(.upArrow, modifiers: [.control, .command])
    fileprivate static let moveDown = KeyboardShortcut(.downArrow, modifiers: [.control, .command])
}
