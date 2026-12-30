import Foundation
import Observation
import os

@MainActor
@Observable
public final class BoardModel {
    public struct Failure: Equatable, Sendable {
        public let edit: BoardEdit
        public let error: EngineError
    }

    public enum Direction: Sendable {
        case up
        case down
        case left
        case right
    }

    private nonisolated static let log = Logger(subsystem: "com.jobengine.kalico", category: "engine")

    private var saved: Board?
    private var pending: [BoardEdit] = []
    private var drafts: [Board.Card.ID: String] = [:]
    public private(set) var selection: Board.Card.ID?
    public private(set) var readError: EngineError?
    public private(set) var failure: Failure?

    @ObservationIgnored private let engine: EngineClient
    @ObservationIgnored private let home: KalicoHome
    @ObservationIgnored private let work = SerialRefresh()

    public init(engine: EngineClient, home: KalicoHome) {
        self.engine = engine
        self.home = home
    }

    public var isLoaded: Bool {
        saved != nil
    }

    public var cooldownDays: Int {
        saved?.cooldownDays ?? 0
    }

    public var cards: [Board.Card] {
        pending.reduce(into: saved?.applications ?? []) { cards, edit in edit.apply(to: &cards) }
    }

    public var openCount: Int {
        cards.count { $0.column != .closed }
    }

    public var selectedCard: Board.Card? {
        selection.flatMap(card)
    }

    public var hasUnsavedWork: Bool {
        !pending.isEmpty || !drafts.isEmpty
    }

    public var isShowingFailure: Bool {
        get { failure != nil }
        set {
            if !newValue {
                failure = nil
            }
        }
    }

    public func refresh() async {
        await work.run { [self] in
            while let edit = pending.first {
                await save(edit)
            }
            await read()
        }
    }

    public func select(_ card: Board.Card.ID?) {
        finishNote()
        selection = card
    }

    public func selectNext(_ direction: Direction) {
        let columns = Dictionary(grouping: cards, by: \.column)
        let filled = Board.Column.allCases.compactMap { columns[$0] }
        guard
            let column = filled.firstIndex(where: { $0.contains { $0.id == selection } }),
            let row = filled[column].firstIndex(where: { $0.id == selection })
        else {
            select(filled.first?.first?.id)
            return
        }
        let target = filled[min(max(column + direction.columns, 0), filled.count - 1)]
        select(target[min(max(row + direction.rows, 0), target.count - 1)].id)
    }

    @discardableResult
    public func move(_ id: Board.Card.ID, to column: Board.Column) -> Bool {
        guard let card = card(id), card.column != column else { return false }
        submit(BoardEdit(card: card, change: .move(to: column)))
        return true
    }

    public func drop(_ dragged: [DraggedCard], on column: Board.Column) -> Bool {
        dragged.map { move($0.id, to: column) }.contains(true)
    }

    public func note(of card: Board.Card) -> String {
        drafts[card.id] ?? card.note ?? ""
    }

    public func write(_ text: String, on card: Board.Card) {
        drafts[card.id] = text
    }

    public func finishNote() {
        if let selection {
            saveNote(of: selection)
        }
    }

    public func add(_ application: NewApplication) async throws(EngineError) {
        let id = try await engine.add(application)
        await refresh()
        select(id)
    }

    public func remove(_ card: Board.Card) {
        submit(BoardEdit(card: card, change: .remove))
    }

    public func finish() async -> Bool {
        for card in drafts.keys {
            saveNote(of: card)
        }
        if !pending.isEmpty {
            await refresh()
        }
        return drafts.isEmpty
    }

    public func resume(of card: Board.Card) -> URL? {
        guard let path = card.resumePath else { return nil }
        let file = URL(filePath: path, relativeTo: home.folder).absoluteURL
        return EngineLinks.canOpen(file) && FileManager.default.fileExists(atPath: file.path) ? file : nil
    }

    private func card(_ id: Board.Card.ID) -> Board.Card? {
        cards.first { $0.id == id }
    }

    private func saveNote(of id: Board.Card.ID) {
        guard let card = card(id), let draft = drafts.removeValue(forKey: id) else { return }
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if text != card.note ?? "" {
            submit(BoardEdit(card: card, change: .note(text)))
        }
    }

    private func submit(_ edit: BoardEdit) {
        pending.append(edit)
        Task { await refresh() }
    }

    private func save(_ edit: BoardEdit) async {
        do throws(EngineError) {
            try await send(edit)
            if var board = saved {
                edit.apply(to: &board.applications)
                show(board)
            }
        } catch {
            Self.log.error("applications: \(error.kind, privacy: .public)")
            failure = Failure(edit: edit, error: error)
            if case let .note(text) = edit.change, drafts[edit.card.id] == nil {
                drafts[edit.card.id] = text
            }
        }
        pending.removeFirst()
    }

    private func send(_ edit: BoardEdit) async throws(EngineError) {
        switch edit.change {
        case let .move(column): try await engine.move(edit.card.id, to: column)
        case let .note(text): try await engine.setNote(text, of: edit.card.id)
        case .remove: try await engine.remove(edit.card.id)
        }
    }

    private func read() async {
        do throws(EngineError) {
            try await show(engine.board())
            readError = nil
        } catch {
            Self.log.error("applications: \(error.kind, privacy: .public)")
            readError = error
        }
    }

    private func show(_ board: Board) {
        let ids = Set(board.applications.map(\.id))
        saved = board
        drafts = drafts.filter { ids.contains($0.key) }
        if let selection, !ids.contains(selection) {
            self.selection = nil
        }
    }
}

extension BoardModel.Direction {
    fileprivate var columns: Int {
        switch self {
        case .up, .down: 0
        case .left: -1
        case .right: 1
        }
    }

    fileprivate var rows: Int {
        switch self {
        case .up: -1
        case .down: 1
        case .left, .right: 0
        }
    }
}
