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
            .hasPlace(.item(part.id))
    }
}

extension View {
    func movesItem(_ part: ItemPart<some ItemValue>, isMoving: Binding<Bool> = .constant(false)) -> some View {
        let drag = DragGesture(minimumDistance: 3, coordinateSpace: .document)
            .onChanged { drag in
                isMoving.wrappedValue = true
                part.drag(drag)
            }
            .onEnded { _ in
                isMoving.wrappedValue = false
                part.choose()
            }
        return simultaneousGesture(drag)
            .help("Arraste para mudar a ordem, ou use ⌃⌘↑ e ⌃⌘↓")
    }
}

struct ItemHandle<Value: ItemValue>: View {
    let part: ItemPart<Value>
    let isShown: Bool
    var size: CGFloat = 9
    @State private var isMoving = false

    var body: some View {
        if isShown || isMoving {
            Image(systemName: "line.3.horizontal")
                .symbolSize(size, .semibold)
                .foregroundStyle(.textMuted)
                .frame(minWidth: size * 1.7, minHeight: 20)
                .contentShape(.rect)
                .movesItem(part, isMoving: $isMoving)
                .pointerStyle(.grabIdle)
                .accessibilityLabel("Mover \(part.item.name)")
        }
    }
}

struct RemoveButton<Value: ItemValue>: View {
    let part: ItemPart<Value>
    let isShown: Bool
    @Environment(\.textScale) private var scale

    var body: some View {
        if isShown {
            Button("Remover \(part.item.name)", systemImage: "minus.circle") { part.resume.remove(part.id) }
                .symbolSize(14, .regular)
                .buttonStyle(.icon)
                .padding(.vertical, -1)
                .help("Remover (⌃⌘⌫)")
        } else {
            Color.clear
                .frame(width: 24 * scale, height: 1)
        }
    }
}

enum ItemCommand: CaseIterable {
    case moveUp
    case moveDown
    case remove

    var title: String {
        switch self {
        case .moveUp: "Mover para cima"
        case .moveDown: "Mover para baixo"
        case .remove: "Remover"
        }
    }

    var key: KeyEquivalent {
        switch self {
        case .moveUp: .upArrow
        case .moveDown: .downArrow
        case .remove: .delete
        }
    }

    @MainActor
    func perform(on item: ItemID, in resume: ResumeModel) {
        switch self {
        case .moveUp: resume.move(item, by: -1)
        case .moveDown: resume.move(item, by: 1)
        case .remove: resume.remove(item)
        }
    }
}

extension View {
    func hasItemMenu(_ part: ItemPart<some ItemValue>) -> some View {
        contextMenu {
            if !part.isSpare {
                ForEach(ItemCommand.allCases, id: \.self) { command in
                    Button(command.title, role: command == .remove ? .destructive : nil) {
                        command.perform(on: part.id, in: part.resume)
                    }
                    .keyboardShortcut(command.key, modifiers: [.control, .command])
                }
            }
        }
    }
}

struct CurrentItemCommands: View {
    let resume: ResumeModel

    var body: some View {
        Group {
            Button(ItemCommand.moveUp.title) { resume.moveCurrentItem(by: -1) }
                .keyboardShortcut(.upArrow, modifiers: [.control, .command])
            Button(ItemCommand.moveDown.title) { resume.moveCurrentItem(by: 1) }
                .keyboardShortcut(.downArrow, modifiers: [.control, .command])
            Button(ItemCommand.remove.title) { resume.removeCurrentItem() }
                .keyboardShortcut("\u{7F}", modifiers: [.control, .command])
        }
        .hidden()
    }
}
