import KalicoCore
import SwiftUI

struct ItemList<Value: ItemValue, Arrangement: Layout, Row: View>: View {
    let list: ResumePart<[Item<Value>]>
    let layout: Arrangement
    var arrangement = ItemDrag.Arrangement.rows
    var isInChosenEntry = false
    var hasSpare = true
    @ViewBuilder let row: (ItemPart<Value>) -> Row
    @Environment(\.documentPlaces) private var places

    var body: some View {
        layout {
            ForEach(list.value) { item in
                let isSpare = item.id == list.value.last?.id && list.resume.isSpare(item)
                if hasSpare || !isSpare {
                    ItemRow(
                        part: ItemPart(
                            item: item, list: list.path, isSpare: isSpare, isAlone: list.value.count == 1,
                            isChosen: isInChosenEntry || item.id == list.resume.chosen, arrangement: arrangement,
                            resume: list.resume, places: places,
                        ),
                        row: row,
                    )
                }
            }
        }
    }
}

@MainActor
struct ItemPart<Value: ItemValue>: @MainActor Equatable {
    let item: Item<Value>
    let list: WritableKeyPath<Resume, [Item<Value>]>
    let isSpare: Bool
    let isAlone: Bool
    let isChosen: Bool
    let arrangement: ItemDrag.Arrangement
    let resume: ResumeModel
    fileprivate let places: DocumentPlaces?

    static func == (one: Self, other: Self) -> Bool {
        one.item == other.item && one.isSpare == other.isSpare && one.isAlone == other.isAlone
            && one.isChosen == other.isChosen && one.list == other.list
    }

    var id: ItemID {
        item.id
    }

    var value: ResumePart<Value> {
        ResumePart(resume: resume, path: list.appending(path: \.[id: item.id]), value: item.value)
    }

    func choose() {
        places?.hold(.item(id))
        resume.choose(id)
    }

    fileprivate func drag(_ drag: DragGesture.Value) {
        let others = resume.draft[keyPath: list].dropLast().map(\.id)
        guard let index = others.firstIndex(of: item.id) else { return }
        let frames = others.compactMap { places?[.item($0)] }
        guard frames.count == others.count else { return }
        let target = ItemDrag.destination(of: index, at: drag.location, among: frames, arrangement)
        if target != index {
            withAnimation(.snappy(duration: 0.2)) { resume.move(item.id, to: target) }
        }
    }
}

private struct ItemRow<Value: ItemValue, Row: View>: View, @MainActor Equatable {
    let part: ItemPart<Value>
    let row: (ItemPart<Value>) -> Row

    static func == (one: Self, other: Self) -> Bool {
        one.part == other.part
    }

    var body: some View {
        row(part)
            .contextMenu {
                if !part.isSpare {
                    ItemMenu(resume: part.resume, item: part.id)
                }
            }
            .hasPlace(.item(part.id))
    }
}

extension View {
    func movesItem(_ part: ItemPart<some ItemValue>) -> some View {
        let drag = DragGesture(minimumDistance: 3, coordinateSpace: .document)
            .onChanged(part.drag)
            .onEnded { _ in part.choose() }
        return simultaneousGesture(drag)
            .help("Arraste para mudar a ordem, ou use ⌃⌘↑ e ⌃⌘↓")
            .accessibilityAction(named: "Mover para cima") { part.resume.move(part.id, by: -1) }
            .accessibilityAction(named: "Mover para baixo") { part.resume.move(part.id, by: 1) }
    }
}

struct ItemHandle<Value: ItemValue>: View {
    let part: ItemPart<Value>
    let isShown: Bool
    var size: CGFloat = 9

    var body: some View {
        Image(systemName: "line.3.horizontal")
            .symbolSize(size, .semibold)
            .foregroundStyle(isShown ? AnyShapeStyle(.textMuted) : AnyShapeStyle(.clear))
            .contentShape(.rect)
            .movesItem(part)
            .pointerStyle(.grabIdle)
            .accessibilityLabel("Mover \(part.item.name)")
    }
}

struct RemoveButton<Value: ItemValue>: View {
    let part: ItemPart<Value>
    let isShown: Bool

    var body: some View {
        Button("Remover \(part.item.name)", systemImage: "minus.circle") { part.resume.remove(part.id) }
            .symbolSize(14, .regular)
            .buttonStyle(.icon)
            .padding(.vertical, -1)
            .opacity(isShown ? 1 : 0)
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

struct CurrentItemCommands: View {
    let resume: ResumeModel

    var body: some View {
        Group {
            Button("Mover para cima") { resume.moveCurrentItem(by: -1) }
                .keyboardShortcut(.moveUp)
            Button("Mover para baixo") { resume.moveCurrentItem(by: 1) }
                .keyboardShortcut(.moveDown)
            Button("Remover") { resume.removeCurrentItem() }
                .keyboardShortcut("\u{7F}", modifiers: [.control, .command])
        }
        .hidden()
    }
}

extension KeyboardShortcut {
    fileprivate static let moveUp = KeyboardShortcut(.upArrow, modifiers: [.control, .command])
    fileprivate static let moveDown = KeyboardShortcut(.downArrow, modifiers: [.control, .command])
}
