import Foundation

protocol ItemListVisitor {
    mutating func visit(_ list: inout [Item<some ItemValue>], in section: ResumeSection, of entry: ItemID?)
}

extension Resume {
    mutating func visitLists(_ visitor: inout some ItemListVisitor) {
        visitor.visit(&titles, in: .summary, of: nil)
        visitor.visit(&skills, in: .skills, of: nil)
        for skill in skills.indices {
            visitor.visit(&skills[skill].value.aliases, in: .skills, of: skills[skill].id)
        }
        visitor.visit(&experience, in: .experience, of: nil)
        for position in experience.indices {
            let entry = experience[position].id
            visitor.visit(&experience[position].value.bullets, in: .experience, of: entry)
            for bullet in experience[position].value.bullets.indices {
                visitor.visit(&experience[position].value.bullets[bullet].value.skills, in: .experience, of: entry)
            }
        }
        visitor.visit(&projects, in: .projects, of: nil)
        for project in projects.indices {
            visitor.visit(&projects[project].value.platforms, in: .projects, of: projects[project].id)
            visitor.visit(&projects[project].value.skills, in: .projects, of: projects[project].id)
        }
        visitor.visit(&education, in: .education, of: nil)
        visitor.visit(&awards, in: .awards, of: nil)
        visitor.visit(&volunteering, in: .volunteering, of: nil)
        visitor.visit(&languages, in: .languages, of: nil)
        visitor.visit(&certifications, in: .certifications, of: nil)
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

    func withOneSpareItemInEachList(besides kept: Set<ItemID>, editing edited: Set<ItemID>) -> Resume {
        var copy = self
        var spares = SpareItem(kept: kept, edited: edited)
        copy.visitLists(&spares)
        return copy
    }

    func place(of id: ItemID) -> ItemPlace? {
        var copy = self
        var search = ItemSearch(id: id)
        copy.visitLists(&search)
        return search.place
    }

    func hasSkill(named name: String) -> Bool {
        skills.contains { skill in
            ([skill.value.name] + skill.value.aliases.map(\.value.text)).contains {
                $0.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
            }
        }
    }
}

struct ItemPlace: Equatable {
    let section: ResumeSection
    let entry: ItemID
    let name: String
    let isBlank: Bool
    let next: ItemID?
    let neighbor: ItemID?
}

private struct Move: ItemListVisitor {
    let id: ItemID
    let destination: (Int) -> Int

    func visit(_ list: inout [Item<some ItemValue>], in _: ResumeSection, of _: ItemID?) {
        let last = list.count - (list.last?.isBlank == true ? 2 : 1)
        guard let index = list.firstIndex(where: { $0.id == id }), index <= last else { return }
        let target = min(max(destination(index), 0), last)
        list.insert(list.remove(at: index), at: target)
    }
}

private struct Removal: ItemListVisitor {
    let id: ItemID

    func visit(_ list: inout [Item<some ItemValue>], in _: ResumeSection, of _: ItemID?) {
        list.removeAll { $0.id == id }
    }
}

private struct BlankSearch: ItemListVisitor {
    var found: Set<ItemID> = []

    mutating func visit(_ list: inout [Item<some ItemValue>], in _: ResumeSection, of _: ItemID?) {
        found.formUnion(list.filter(\.isBlank).map(\.id))
    }
}

private struct BlankRemoval: ItemListVisitor {
    let kept: Set<ItemID>

    func visit(_ list: inout [Item<some ItemValue>], in _: ResumeSection, of _: ItemID?) {
        list.removeAll { $0.isBlank && !kept.contains($0.id) }
    }
}

private struct SpareItem: ItemListVisitor {
    let kept: Set<ItemID>
    let edited: Set<ItemID>

    func visit(_ list: inout [Item<some ItemValue>], in _: ResumeSection, of _: ItemID?) {
        let last = list.last?.id
        list.removeAll { $0.isBlank && !kept.contains($0.id) && !edited.contains($0.id) && $0.id != last }
        if list.last.map({ !$0.isBlank || kept.contains($0.id) }) ?? true {
            list.append(Item())
        }
    }
}

private struct ItemSearch: ItemListVisitor {
    let id: ItemID
    var place: ItemPlace?

    mutating func visit(_ list: inout [Item<some ItemValue>], in section: ResumeSection, of entry: ItemID?) {
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        let (item, following) = (list[index], list.dropFirst(index + 1))
        place = ItemPlace(
            section: section, entry: entry ?? id, name: item.name, isBlank: item.isBlank, next: following.first?.id,
            neighbor: (following.first { !$0.isBlank } ?? list.prefix(index).last { !$0.isBlank })?.id,
        )
    }
}
