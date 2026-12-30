import Foundation

protocol ItemListVisitor {
    mutating func visit(_ list: inout [Item<some ItemValue>])
}

extension Resume {
    mutating func visitLists(_ visitor: inout some ItemListVisitor) {
        visitor.visit(&titles)
        visitor.visit(&skills)
        for skill in skills.indices {
            visitor.visit(&skills[skill].value.aliases)
        }
        visitor.visit(&experience)
        for position in experience.indices {
            visitor.visit(&experience[position].value.bullets)
            for bullet in experience[position].value.bullets.indices {
                visitor.visit(&experience[position].value.bullets[bullet].value.skills)
            }
        }
        visitor.visit(&projects)
        for project in projects.indices {
            visitor.visit(&projects[project].value.platforms)
            visitor.visit(&projects[project].value.skills)
        }
        visitor.visit(&education)
        visitor.visit(&awards)
        visitor.visit(&volunteering)
        visitor.visit(&languages)
        visitor.visit(&certifications)
    }

    public mutating func move(_ id: ItemID, to index: Int) {
        var move = Move(id: id) { _ in index }
        visitLists(&move)
    }

    public mutating func move(_ id: ItemID, by offset: Int) {
        var move = Move(id: id) { $0 + offset }
        visitLists(&move)
    }

    public mutating func remove(_ id: ItemID) {
        var removal = Removal(id: id)
        visitLists(&removal)
    }

    var blankItems: Set<ItemID> {
        var copy = self
        var search = BlankSearch()
        copy.visitLists(&search)
        return search.found
    }

    func withoutBlankItems(except kept: Set<ItemID>) -> Resume {
        var copy = self
        var cleaning = BlankRemoval(kept: kept)
        copy.visitLists(&cleaning)
        return copy
    }

    func withOneSpareItemInEachList(besides kept: Set<ItemID>, editing edited: ItemID?) -> Resume {
        var copy = self
        var spares = SpareItem(kept: kept, edited: edited)
        copy.visitLists(&spares)
        return copy
    }

    func entries(in section: ResumeSection) -> [ItemID] {
        switch section {
        case .experience: experience.filter { !$0.isBlank }.map(\.id)
        case .projects: projects.filter { !$0.isBlank }.map(\.id)
        case .education: education.filter { !$0.isBlank }.map(\.id)
        case .volunteering: volunteering.filter { !$0.isBlank }.map(\.id)
        case .personal, .summary, .skills, .awards, .languages, .certifications: []
        }
    }

    func place(of id: ItemID) -> ItemPlace? {
        var copy = self
        var search = ItemSearch(id: id)
        copy.visitLists(&search)
        return search.place
    }
}

struct ItemPlace: Equatable {
    let name: String
    let isBlank: Bool
    let next: ItemID?
}

private struct Move: ItemListVisitor {
    let id: ItemID
    let destination: (Int) -> Int

    func visit(_ list: inout [Item<some ItemValue>]) {
        let last = list.count - (list.last?.isBlank == true ? 2 : 1)
        guard let index = list.firstIndex(where: { $0.id == id }), index <= last else { return }
        let target = min(max(destination(index), 0), last)
        list.insert(list.remove(at: index), at: target)
    }
}

private struct Removal: ItemListVisitor {
    let id: ItemID

    func visit(_ list: inout [Item<some ItemValue>]) {
        list.removeAll { $0.id == id }
    }
}

private struct BlankSearch: ItemListVisitor {
    var found: Set<ItemID> = []

    mutating func visit(_ list: inout [Item<some ItemValue>]) {
        found.formUnion(list.filter(\.isBlank).map(\.id))
    }
}

private struct BlankRemoval: ItemListVisitor {
    let kept: Set<ItemID>

    func visit(_ list: inout [Item<some ItemValue>]) {
        list.removeAll { $0.isBlank && !kept.contains($0.id) }
    }
}

private struct SpareItem: ItemListVisitor {
    let kept: Set<ItemID>
    let edited: ItemID?

    func visit(_ list: inout [Item<some ItemValue>]) {
        let last = list.last?.id
        list.removeAll { $0.isBlank && !kept.contains($0.id) && $0.id != last && $0.id != edited }
        if list.last.map({ !$0.isBlank || kept.contains($0.id) }) ?? true {
            list.append(Item())
        }
    }
}

private struct ItemSearch: ItemListVisitor {
    let id: ItemID
    var place: ItemPlace?

    mutating func visit(_ list: inout [Item<some ItemValue>]) {
        if let index = list.firstIndex(where: { $0.id == id }) {
            let item = list[index]
            place = ItemPlace(name: item.name, isBlank: item.isBlank, next: list.dropFirst(index + 1).first?.id)
        }
    }
}
