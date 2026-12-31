public struct JobSelection: Equatable, Sendable {
    public private(set) var ids: Set<FoundJob.ID> = []
    public private(set) var cursor: FoundJob.ID?
    private var anchor: FoundJob.ID?

    mutating func select(_ id: FoundJob.ID?) {
        ids = id.map { [$0] } ?? []
        (cursor, anchor) = (id, id)
    }

    mutating func toggle(_ id: FoundJob.ID) {
        guard ids != [id] else { return }
        if ids.remove(id) == nil {
            ids.insert(id)
        }
        (cursor, anchor) = (id, id)
    }

    mutating func extend(to id: FoundJob.ID, in rows: [FoundJob.ID]) {
        guard
            let start = anchor.flatMap(rows.firstIndex), let last = cursor.flatMap(rows.firstIndex),
            let end = rows.firstIndex(of: id)
        else { return select(id) }
        ids.subtract(rows[min(start, last) ... max(start, last)])
        ids.formUnion(rows[min(start, end) ... max(start, end)])
        cursor = id
    }

    mutating func selectAll(_ rows: [FoundJob.ID]) {
        ids = Set(rows)
    }

    mutating func follow(_ rows: [FoundJob.ID], after old: [FoundJob.ID]) {
        let isListed = Set(rows).contains
        ids = ids.filter(isListed)
        if ids.isEmpty {
            let place = cursor.flatMap(old.firstIndex) ?? 0
            select(old[place...].first(where: isListed) ?? old[..<place].last(where: isListed) ?? rows.first)
        }
        cursor = cursor.flatMap { isListed($0) ? $0 : rows.last(where: ids.contains) }
        anchor = anchor.flatMap { isListed($0) ? $0 : cursor }
    }
}
