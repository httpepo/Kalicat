import Foundation
@testable import KalicoCore
import Observation
import Testing

@MainActor
struct BoardModelTests {
    private let fake: FakeBoard
    private let model: BoardModel

    init() throws {
        fake = try FakeBoard()
        try fake.put(1, "Acme")
        try fake.put(2, "Beta", in: .interview, note: "Call on Thursday")
        try fake.put(3, "Gamma", in: .closed, byHand: true)
        model = BoardModel(engine: fake.engine, home: fake.home)
    }

    private func card(_ id: Board.Card.ID) throws -> Board.Card {
        try #require(model.cards.first { $0.id == id })
    }

    private func shown(_ value: @escaping @MainActor @Sendable () -> String?) -> Task<[String?], Never> {
        Task {
            var values: [String?] = []
            for await next in Observations(value) where values.last != next {
                values.append(next)
            }
            return values
        }
    }

    @Test func readingShowsTheCardsOfTheEngine() async throws {
        #expect(!model.isLoaded)
        await model.refresh()

        #expect(model.isLoaded)
        #expect(model.cards.map(\.company) == ["Acme", "Beta", "Gamma"])
        #expect(model.openCount == 2)
        #expect(model.cooldownDays == 120)
    }

    @Test func aMoveShowsBeforeTheEngineAnswers() async throws {
        await model.refresh()
        try fake.hold(.move)
        model.move(1, to: .interview)

        #expect(try card(1).column == .interview)
        #expect(try fake.column(of: 1) == "sent")

        try fake.release(.move)
        await model.refresh()
        #expect(try card(1).column == .interview)
        #expect(try fake.column(of: 1) == "interview")
        #expect(model.failure == nil)
    }

    @Test func aRefusedMoveGoesBackWithTheReasonOfTheEngine() async throws {
        await model.refresh()
        try fake.refuse(.move, "application #1: database is locked")
        model.move(1, to: .offer)
        #expect(try card(1).column == .offer)
        await model.refresh()

        #expect(try card(1).column == .sent)
        #expect(model.failure?.title == "Não foi possível mover Acme para Proposta")
        #expect(model.failure?.error.explanation == "Error: application #1: database is locked")
        model.isShowingFailure = false
        #expect(model.failure == nil)
    }

    @Test func quickMovesEndWhereTheLastOnePutTheCard() async throws {
        await model.refresh()
        try fake.hold(.move)
        model.move(1, to: .interview)
        try await fake.waitForCall("move 1 interview")
        model.move(1, to: .closed)
        model.move(1, to: .offer)
        #expect(try card(1).column == .offer)

        try fake.release(.move)
        await model.refresh()
        #expect(try card(1).column == .offer)
        #expect(try fake.column(of: 1) == "offer")
        #expect(fake.edits == ["move 1 interview", "move 1 closed", "move 1 offer"])
    }

    @Test func movingBackDuringAMoveEndsAtTheStart() async throws {
        await model.refresh()
        try fake.hold(.move)
        model.move(1, to: .interview)
        model.move(1, to: .sent)
        try fake.release(.move)
        await model.refresh()

        #expect(try card(1).column == .sent)
        #expect(try fake.column(of: 1) == "sent")
    }

    @Test func aRefreshDuringAMoveNeverShowsTheOldColumn() async throws {
        await model.refresh()
        let model = model
        let columns = shown { model.cards.first?.column.rawValue }
        await Task.yield()
        try fake.hold(.move)
        model.move(1, to: .interview)
        let refresh = Task { await model.refresh() }
        try await fake.waitForCall("move 1 interview")
        try fake.release(.move)
        await refresh.value
        await model.refresh()
        columns.cancel()

        #expect(await columns.value == ["sent", "interview"])
    }

    @Test func aMoveDuringARefreshNeverShowsTheOldColumn() async throws {
        await model.refresh()
        let model = model
        let columns = shown { model.cards.first?.column.rawValue }
        await Task.yield()
        try fake.hold(.read)
        let refresh = Task { await model.refresh() }
        try await fake.waitForCall("--json", times: 2)
        model.move(1, to: .interview)
        try await Task.sleep(for: .milliseconds(200))
        try fake.release(.read)
        await refresh.value
        await model.refresh()
        columns.cancel()

        #expect(await columns.value == ["sent", "interview"])
        #expect(try fake.column(of: 1) == "interview")
    }

    @Test func aCardDroppedWhereItWasStaysAndTheEngineIsNotCalled() async throws {
        await model.refresh()

        #expect(try !model.drop([DraggedCard(card(1))], on: .sent))
        #expect(try model.drop([DraggedCard(card(1))], on: .confirmed))
        await model.refresh()
        #expect(try card(1).column == .confirmed)
        #expect(fake.edits == ["move 1 confirmed"])
    }

    @Test func aCardThatLeftTheBoardIsNotMoved() async throws {
        await model.refresh()
        let dragged = try DraggedCard(card(3))
        try FileManager.default.removeItem(at: fake.file("cards/3"))
        await model.refresh()

        #expect(!model.drop([dragged], on: .offer))
        #expect(fake.edits.isEmpty)
    }

    @Test func aNoteIsSavedWhenEditingEnds() async throws {
        await model.refresh()
        model.select(1)
        try model.write("  Call Ana\n", on: card(1))
        await model.refresh()
        #expect(fake.edits.isEmpty)
        #expect(try model.note(of: card(1)) == "  Call Ana\n")

        model.finishNote()
        #expect(try card(1).note == "Call Ana")
        await model.refresh()
        #expect(try fake.note(of: 1) == "Call Ana")
        #expect(try card(1).note == "Call Ana")
        #expect(!model.hasUnsavedWork)
    }

    @Test func aNoteIsSavedWhenAnotherCardIsSelected() async throws {
        await model.refresh()
        model.select(1)
        try model.write("Call Ana", on: card(1))
        model.select(2)

        #expect(try model.note(of: card(2)) == "Call on Thursday")
        await model.refresh()
        #expect(try fake.note(of: 1) == "Call Ana")
        #expect(try fake.note(of: 2) == "Call on Thursday")
    }

    @Test func finishingWaitsForEverythingToBeSaved() async throws {
        await model.refresh()
        model.select(1)
        model.move(2, to: .offer)
        try model.write("Call Ana", on: card(1))
        #expect(model.hasUnsavedWork)

        #expect(await model.finish())
        #expect(try fake.note(of: 1) == "Call Ana")
        #expect(try fake.column(of: 2) == "offer")
        #expect(!model.hasUnsavedWork)
    }

    @Test func finishingWithNothingToSaveDoesNotCallTheEngine() async throws {
        await model.refresh()

        #expect(await model.finish())
        #expect(fake.calls == ["--json"])
    }

    @Test func aNoteThatDidNotChangeIsNotSaved() async throws {
        await model.refresh()
        model.select(2)
        try model.write("Call on Thursday ", on: card(2))
        model.finishNote()
        await model.refresh()

        #expect(fake.edits.isEmpty)
    }

    @Test func clearingANoteRemovesIt() async throws {
        await model.refresh()
        model.select(2)
        try model.write(" \n", on: card(2))
        model.finishNote()

        #expect(try card(2).note == nil)
        await model.refresh()
        #expect(try fake.note(of: 2).isEmpty)
        #expect(try card(2).note == nil)
    }

    @Test func aRefreshNeverChangesTheTextBeingTyped() async throws {
        await model.refresh()
        model.select(2)
        try model.write("Call on Friday", on: card(2))
        try fake.put(2, "Beta", in: .offer, note: "Changed in the terminal")
        await model.refresh()

        #expect(try model.note(of: card(2)) == "Call on Friday")
        #expect(try card(2).column == .offer)
        model.finishNote()
        await model.refresh()
        #expect(try fake.note(of: 2) == "Call on Friday")
    }

    @Test func typingWhileTheNoteIsSavedKeepsTheNewText() async throws {
        await model.refresh()
        model.select(1)
        try model.write("Call Ana", on: card(1))
        try fake.hold(.note)
        model.finishNote()
        try model.write("Call Ana on Friday", on: card(1))
        try fake.release(.note)
        await model.refresh()

        #expect(try fake.note(of: 1) == "Call Ana")
        #expect(try model.note(of: card(1)) == "Call Ana on Friday")
        #expect(await model.finish())
        #expect(try fake.note(of: 1) == "Call Ana on Friday")
    }

    @Test func aRefusedNoteStaysInTheEditorUntilItIsSaved() async throws {
        await model.refresh()
        model.select(1)
        try fake.refuse(.note, "disk full")
        try model.write("Call Ana", on: card(1))
        model.select(2)
        await model.refresh()

        #expect(model.failure?.title == "Não foi possível salvar a anotação de Acme")
        #expect(try card(1).note == nil)
        #expect(try model.note(of: card(1)) == "Call Ana")
        #expect(await !model.finish())
        #expect(try model.note(of: card(1)) == "Call Ana")

        try fake.accept(.note)
        #expect(await model.finish())
        #expect(try fake.note(of: 1) == "Call Ana")
    }

    @Test func aRefusalNeverReplacesTheTextTypedAfterIt() async throws {
        await model.refresh()
        model.select(1)
        try fake.hold(.note)
        try fake.refuse(.note, "disk full")
        try model.write("Call Ana", on: card(1))
        model.finishNote()
        try await fake.waitForCall("note 1")
        try model.write("Call Ana on Friday", on: card(1))
        try fake.release(.note)
        await model.refresh()

        #expect(model.failure != nil)
        #expect(try model.note(of: card(1)) == "Call Ana on Friday")
    }

    @Test func aRemovedCardLeavesAtOnceAndTakesItsTextAndTheSelection() async throws {
        await model.refresh()
        model.select(3)
        try model.write("Never mind", on: card(3))
        try fake.hold(.remove)
        try model.remove(card(3))

        #expect(model.cards.map(\.id) == [1, 2])
        #expect(model.selectedCard == nil)
        try fake.release(.remove)
        await model.refresh()
        #expect(model.cards.map(\.id) == [1, 2])
        #expect(model.selection == nil)
        #expect(!model.hasUnsavedWork)
        #expect(fake.edits == ["remove 3"])
    }

    @Test func aRefusedRemovalBringsTheCardBackAsItWas() async throws {
        await model.refresh()
        model.select(3)
        try model.write("Never mind", on: card(3))
        try fake.refuse(.remove, "only one added by hand can be removed")
        try model.remove(card(3))
        model.finishNote()
        await model.refresh()

        #expect(model.failure?.title == "Não foi possível remover Gamma")
        #expect(model.selectedCard?.company == "Gamma")
        #expect(try model.note(of: card(3)) == "Never mind")
    }

    @Test func aNewCardIsSelectedAndDoesNotInheritFromTheOneThatHadItsNumber() async throws {
        await model.refresh()
        model.select(3)
        try model.write("Text of Gamma", on: card(3))
        try model.remove(card(3))
        await model.refresh()
        var application = NewApplication()
        application.company = "Delta"
        application.title = "Swift Engineer"
        try await model.add(application)

        let delta = try #require(model.selectedCard)
        #expect(delta.id == 3)
        #expect(delta.company == "Delta")
        #expect(model.note(of: delta).isEmpty)
    }

    @Test func aRefusedApplicationIsReportedToWhoAskedForIt() async throws {
        await model.refresh()
        try fake.refuse(.add, "--date 2027-01-01 is in the future")

        await #expect(throws: EngineError.failed(exitCode: 1, output: "Error: --date 2027-01-01 is in the future")) {
            try await model.add(NewApplication())
        }
        #expect(model.failure == nil)
        #expect(model.cards.count == 3)
    }

    @Test func theSelectionEndsWhenItsCardLeavesTheBoard() async throws {
        await model.refresh()
        model.select(3)
        try FileManager.default.removeItem(at: fake.file("cards/3"))
        await model.refresh()

        #expect(model.selection == nil)
    }

    @Test func aFailedReadKeepsTheCardsAndClearsWhenItWorksAgain() async throws {
        await model.refresh()
        try fake.refuse(.read, "database is locked")
        await model.refresh()
        #expect(model.readError?.explanation == "Error: database is locked")
        #expect(model.cards.count == 3)

        try fake.accept(.read)
        await model.refresh()
        #expect(model.readError == nil)
    }

    @Test func movingChangesTheNumberOfOpenCardsAtOnce() async throws {
        await model.refresh()
        try fake.hold(.move)
        model.move(1, to: .closed)
        #expect(model.openCount == 1)
        try fake.release(.move)
        await model.refresh()
    }

    @Test func movingAnExpiredCardTakesItsTagAtOnce() async throws {
        try fake.put(4, "Delta", in: .closed, expired: true)
        await model.refresh()
        #expect(try card(4).tag != nil)
        #expect(model.openCount == 2)

        try fake.hold(.move)
        model.move(4, to: .interview)
        #expect(try card(4).tag == nil)
        #expect(model.openCount == 3)
        try fake.release(.move)
        await model.refresh()
        #expect(try card(4).column == .interview)
        #expect(try card(4).tag == nil)
    }

    @Test func aRefusedMoveGivesTheTagBack() async throws {
        try fake.put(4, "Delta", in: .closed, expired: true)
        await model.refresh()
        try fake.refuse(.move, "application #4: database is locked")
        model.move(4, to: .interview)
        await model.refresh()

        #expect(try card(4).column == .closed)
        #expect(try card(4).tag != nil)
    }

    @Test func arrowsWalkTheColumnsThatHaveCards() async throws {
        try fake.put(4, "Delta", in: .interview)
        await model.refresh()
        var path: [String?] = []
        for direction: BoardModel.Direction in [.down, .up, .right, .down, .down, .right, .right, .left, .up, .left] {
            model.selectNext(direction)
            path.append(model.selectedCard?.company)
        }

        #expect(path == ["Acme", "Acme", "Beta", "Delta", "Delta", "Gamma", "Gamma", "Beta", "Beta", "Acme"])
    }

    @Test func arrowsOnAnEmptyBoardDoNothing() {
        model.selectNext(.down)

        #expect(model.selection == nil)
    }

    @Test func theResumeOpensOnlyWhenItsFileIsThere() async throws {
        try fake.put(4, "Delta", resume: "data/resumes/Delta.pdf")
        try fake.put(5, "Eta", resume: "data/resumes/gone.pdf")
        try fake.put(6, "Theta", resume: "data/resumes/run.command")
        try write("%PDF", to: fake.file("data/resumes/Delta.pdf"))
        try write("#!/bin/sh", to: fake.file("data/resumes/run.command"))
        await model.refresh()

        #expect(try model.resume(of: card(4))?.path == fake.file("data/resumes/Delta.pdf").path)
        #expect(try [1, 5, 6].map { try model.resume(of: card($0)) } == [nil, nil, nil])
    }
}
