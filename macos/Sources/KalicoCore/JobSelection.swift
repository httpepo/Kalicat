public struct JobSelection: Equatable, Sendable {
    public private(set) var ids: Set<FoundJob.ID> = []
    public private(set) var cursor: FoundJob.ID?
    private var anchor: FoundJob.ID?

    mutating func select(_ id: FoundJob.ID?) {
        ids = id.map { [$0] } ?? []
        (cursor, anchor) = (id, id)
    }

    mutating func toggle(_ id: FoundJob.ID, in rows: [FoundJob.ID]) {
        guard ids != [id] else { return }
        if ids.remove(id) == nil {
            ids.insert(id)
        }
        cursor = Self.closest(to: id, in: rows, where: ids.contains)
        anchor = cursor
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
            select(Self.closest(to: cursor, in: old, where: isListed) ?? rows.first)
        }
        cursor = Self.closest(to: cursor, in: old, where: ids.contains) ?? cursor
        anchor = anchor.flatMap { isListed($0) ? $0 : cursor }
    }

    private static func closest(
        to id: FoundJob.ID?, in rows: [FoundJob.ID], where isWanted: (FoundJob.ID) -> Bool,
    ) -> FoundJob.ID? {
        let place = id.flatMap(rows.firstIndex) ?? 0
        return rows[place...].first(where: isWanted) ?? rows[..<place].last(where: isWanted)
    }
}
