import Foundation
@testable import KalicoCore
import Testing

@MainActor
struct ResumeModelTests {
    private static let script = """
    #!/bin/sh
    while [ -f "$2.hold" ]; do sleep 0.02; done
    case "$2" in
    show)
      if [ -f show.error ]; then cat show.error >&2; exit 1; fi
      cat show.json ;;
    save)
      cat > request.json
      echo "$@" >> saves.txt
      if [ -f save.error ]; then cat save.error >&2; exit 1; fi
      if [ -f saved.json ]; then mv saved.json show.json; fi
      cat save.json ;;
    esac
    """

    private let folder: TemporaryFolder
    private let home: KalicoHome
    private let model: ResumeModel
    private let cv: [String: Any]

    init() throws {
        folder = try TemporaryFolder()
        home = KalicoHome(folder: folder.url)
        let engine = folder.url.appending(path: "job-engine")
        try write(Self.script, to: engine)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: engine.path)
        try write("personal: {}", to: home.url(of: .masterCV))
        model = ResumeModel(
            engine: EngineClient(executable: engine, home: folder.url, timeout: .seconds(20)), home: home,
        )
        let golden = try JSONSerialization.jsonObject(with: Golden.data("cv")) as? [String: Any]
        cv = try #require(golden?["cv"] as? [String: Any])
        try onDisk("v1", cv)
    }

    private func put(_ object: [String: Any], in file: String) throws {
        let data = try JSONSerialization.data(withJSONObject: object.merging(["schema": 1]) { old, _ in old })
        try data.write(to: folder.url.appending(path: file), options: .atomic)
    }

    private func onDisk(_ version: String, _ cv: [String: Any], problems: [String] = []) throws {
        try put(["version": version, "cv": cv, "problems": problems], in: "show.json")
    }

    private func onSave(_ answer: [String: Any]) throws {
        try put(answer, in: "save.json")
    }

    private func onSave(_ version: String, _ cv: [String: Any]) throws {
        try onSave(["saved": true, "version": version])
        try put(["version": version, "cv": cv, "problems": []], in: "saved.json")
    }

    private func has(_ file: String, _ text: String?) throws {
        let url = folder.url.appending(path: file)
        if let text {
            try write(text, to: url)
        } else {
            try FileManager.default.removeItem(at: url)
        }
    }

    private func request() throws -> (version: String, cv: [String: Any]) {
        let data = try Data(contentsOf: folder.url.appending(path: "request.json"))
        let request = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try (#require(request["version"] as? String), #require(request["cv"] as? [String: Any]))
    }

    private var saves: Int {
        let calls = try? String(contentsOf: folder.url.appending(path: "saves.txt"), encoding: .utf8)
        return calls?.split(separator: "\n").count ?? 0
    }

    private func with(_ list: String, _ items: [Any]) -> [String: Any] {
        cv.merging([list: items]) { _, new in new }
    }

    private func add(_ text: String, to list: WritableKeyPath<Resume, [Item<Resume.Line>]>) throws {
        let spare = try #require(model.draft[keyPath: list].last)
        #expect(model.isSpare(spare))
        model.draft[keyPath: list][id: spare.id].text = text
    }

    private func waitUntil(_ condition: () -> Bool) async {
        for _ in 0 ..< 500 where !condition() {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test func aLoadedResumeHasNothingToSave() async {
        #expect(!model.isLoaded)
        await model.refresh()

        #expect(model.isLoaded)
        #expect(!model.hasChanges)
        #expect(model.draft.personal.email == "ana@souza.dev")
        await model.save()
        #expect(saves == 0)
    }

    @Test func anEditUndoneByHandIsNoChange() async throws {
        await model.refresh()
        let (first, second) = (model.draft.titles[0].id, model.draft.titles[1].id)
        let edits: [(change: () throws -> Void, undo: () throws -> Void)] = [
            ({ model.draft.personal.phone = "1" }, { model.draft.personal.phone = "+55 41 90000-0000" }),
            ({ model.draft.languages[1].value.level = nil }, { model.draft.languages[1].value.level = "Fluent" }),
            ({ model.draft.skills[1].value.years = 3 }, { model.draft.skills[1].value.years = 2.5 }),
            ({ model.move(first, by: 1) }, { model.move(second, by: 1) }),
            ({ model.remove(model.draft.awards[1].id) }, { try add("Best accessibility app 2020", to: \.awards) }),
            ({ try add("Tech Lead", to: \.titles) }, { model.draft.titles[3].value.text = "" }),
        ]

        for (number, edit) in edits.enumerated() {
            try edit.change()
            #expect(model.hasChanges, "edit \(number)")
            try edit.undo()
            #expect(!model.hasChanges, "edit \(number)")
        }
    }

    @Test func swappingTwoEqualItemsIsNoChange() async throws {
        try onDisk("v1", with("awards", ["Finalist", "Finalist"]))
        await model.refresh()
        let ids = model.draft.awards.map(\.id)
        model.move(ids[0], by: 1)

        #expect(model.draft.awards.prefix(2).map(\.id) == [ids[1], ids[0]])
        #expect(!model.hasChanges)
    }

    @Test func typingInTheLastItemGrowsTheListAndKeepsTheItem() async throws {
        await model.refresh()
        let spare = try #require(model.draft.awards.last).id
        model.focus = ResumeField(.text, of: spare)
        #expect(!model.hasChanges)
        model.draft.awards[id: spare].text = "F"

        #expect(model.draft.awards.map(\.value.text).suffix(2) == ["F", ""])
        #expect(model.draft.awards.dropLast().last?.id == spare)
        #expect(model.hasChanges)
    }

    @Test func aSaveSendsEverySectionAndOnlyWhatWasTyped() async throws {
        await model.refresh()
        try add("  Tech Lead ", to: \.titles)
        model.focus = ResumeField(.text, of: model.draft.experience.last?.id)
        let titles = try #require(cv["titles"] as? [String]) + ["  Tech Lead "]
        try onSave("v2", with("titles", titles))
        await model.save()

        #expect(try request().version == "v1")
        #expect(try request().cv as NSDictionary == with("titles", titles) as NSDictionary)
        #expect(!model.hasChanges)
        #expect(model.notice == .saved)

        model.draft.personal.city = "Recife"
        #expect(model.notice == nil)
        try onSave(["saved": false, "reason": "changed", "problems": []])
        await model.save()
        #expect(try request().version == "v2")
    }

    @Test func whatIsTypedDuringASaveIsStillToBeSaved() async throws {
        await model.refresh()
        model.draft.personal.city = "Recife"
        try onSave("v2", cv)
        try has("save.hold", "")
        let save = Task { await model.save() }
        await waitUntil { model.isSaving }
        model.draft.personal.city = "Recife, PE"
        try has("save.hold", nil)
        await save.value

        #expect(try (request().cv["personal"] as? [String: Any])?["city"] as? String == "Recife")
        #expect(model.draft.personal.city == "Recife, PE")
        #expect(model.hasChanges)
        #expect(model.notice == nil)
        #expect(model.disk == .asLoaded)
    }

    @Test func aSaveAskedForDuringAnotherIsNotLost() async throws {
        await model.refresh()
        model.draft.personal.city = "Recife"
        try onSave("v2", cv)
        try has("save.hold", "")
        let first = Task { await model.save() }
        await waitUntil { model.isSaving }
        model.draft.personal.city = "Olinda"
        let second = Task { await model.save() }
        await Task.yield()
        try has("save.hold", nil)
        await first.value
        await second.value

        #expect(saves == 2)
        #expect(try request().version == "v2")
        #expect(!model.hasChanges)
    }

    @Test func aRefusedResumeKeepsTheEditsAndSaysWhereTheProblemIs() async throws {
        await model.refresh()
        let position = model.draft.experience[0]
        model.draft.experience[0].value.bullets[1].value.text = ""
        model.draft.experience[0].value.bullets[1].value.skills = [Item()]
        model.draft.experience[0].value.bullets[2].value.text = "Shipped <feature>"
        let bullet = position.value.bullets[2].id
        try onSave(["saved": false, "reason": "invalid", "problems": [
            "experience[0].bullets[1] still has <placeholders>", "line 3: something new",
        ]])
        await model.save()

        #expect(model.refusal == .invalid(model.problems))
        #expect(model.hasChanges)
        #expect(model.problems.map(\.text) == [
            "Em Vela Robotics, o item 2 ainda tem um trecho entre < e > para preencher.", "line 3: something new",
        ])
        #expect(model.problemCount == 2)
        #expect(model.problemsTitle == "2 problemas no currículo")
        #expect(model.problemsAdvice == "Nada foi salvo. Corrija e salve de novo.")

        model.move(bullet, to: 0)
        try model.show(#require(model.problems[0].spot))
        #expect(model.section == .experience)
        #expect(model.focus == ResumeField(.text, of: bullet))
        #expect(model.chosen == position.id)

        try onSave("v2", cv)
        await model.save()
        #expect(model.refusal == nil)
        #expect(model.problems.isEmpty)
        #expect(model.notice == .saved)
    }

    @Test func aSaveOverAFileThatChangedAsksAndKeepsTheEdits() async throws {
        await model.refresh()
        model.draft.personal.city = "Recife"
        try onDisk("v9", with("awards", ["Another award"]))
        try onSave(["saved": false, "reason": "changed", "problems": []])
        await model.save()

        #expect(model.isAskingToReload)
        #expect(model.disk == .changed)
        #expect(model.draft.personal.city == "Recife")
        #expect(model.hasChanges)

        model.isAskingToReload = false
        await model.refresh()
        #expect(model.draft.personal.city == "Recife")

        await model.reload()
        #expect(model.draft.personal.city == "Curitiba")
        #expect(model.draft.awards.first?.value.text == "Another award")
        #expect(model.disk == .asLoaded)
        #expect(!model.hasChanges)
    }

    @Test func aSaveThatFailsKeepsTheEditsAndCanBeRepeated() async throws {
        await model.refresh()
        model.draft.personal.city = "Recife"
        try has("save.error", "Error: disk full")
        await model.save()

        #expect(model.refusal == .failed(.failed(exitCode: 1, output: "Error: disk full")))
        #expect(model.draft.personal.city == "Recife")
        #expect(model.hasChanges)

        try has("save.error", nil)
        try onSave("v2", cv)
        await model.save()
        #expect(model.refusal == nil)
        #expect(!model.hasChanges)
    }

    @Test func aSaveThatWorkedWithoutAnAnswerIsNotAConflict() async throws {
        await model.refresh()
        model.draft.awards.removeAll()
        try has("save.error", "Error: killed")
        try onDisk("v2", with("awards", []))
        await model.save()

        #expect(model.disk == .asLoaded)
        #expect(!model.hasChanges)
    }

    @Test func aFileThatChangesIsLoadedAgainWhenNothingIsEdited() async throws {
        let follow = Task { await model.followFile() }
        defer { follow.cancel() }
        await waitUntil { model.isLoaded }
        try await Task.sleep(for: .milliseconds(300))
        try onDisk("v2", with("awards", ["Another award"]))
        try write("changed", to: home.url(of: .masterCV))
        await waitUntil { model.draft.awards.first?.value.text == "Another award" }

        #expect(model.draft.awards.first?.value.text == "Another award")
        #expect(!model.hasChanges)

        model.draft.personal.city = "Recife"
        try onDisk("v3", cv)
        try write("changed again", to: home.url(of: .masterCV))
        await waitUntil { model.disk != .asLoaded }

        #expect(model.disk == .changed)
        #expect(!model.isAskingToReload)
        #expect(model.draft.personal.city == "Recife")
        #expect(model.draft.awards.first?.value.text == "Another award")
    }

    @Test func aConflictEndsWhenTheFileIsBackOrTheEditsAreGone() async throws {
        await model.refresh()
        model.draft.personal.city = "Recife"
        try onDisk("v2", with("awards", []))
        await model.refresh()
        #expect(model.disk == .changed)

        try onDisk("v1", cv)
        await model.refresh()
        #expect(model.disk == .asLoaded)
        #expect(model.draft.personal.city == "Recife")

        try onDisk("v2", with("awards", []))
        await model.refresh()
        model.draft.personal.city = "Curitiba"
        await model.refresh()
        #expect(model.disk == .asLoaded)
        #expect(model.draft.awards.map(\.value.text) == [""])
    }

    @Test func aFileThatIsNotYAMLShowsTheErrorOfTheEngine() async throws {
        let broken = EngineError.failed(exitCode: 1, output: "Error: yaml: line 3: did not find expected key")
        try has("show.error", "Error: yaml: line 3: did not find expected key")
        await model.refresh()
        #expect(model.disk == .unreadable(broken))
        #expect(!model.isLoaded)
        #expect(model.problemCount == 1)

        try has("show.error", nil)
        await model.refresh()
        #expect(model.disk == .asLoaded)
        #expect(model.isLoaded)
        #expect(model.problemCount == 0)

        model.draft.personal.city = "Recife"
        try has("show.error", "Error: yaml: line 3: did not find expected key")
        await model.refresh()
        #expect(model.disk == .unreadable(broken))
        #expect(model.draft.personal.city == "Recife")
        #expect(model.isLoaded)
        #expect(model.hasChanges)

        #expect(model.problemCount == 1)

        model.draft.personal.city = "Curitiba"
        await model.refresh()
        #expect(!model.isLoaded)
        #expect(model.disk == .unreadable(broken))
    }

    @Test func anEngineThatDoesNotAnswerLeavesTheResumeOnScreen() async throws {
        await model.refresh()
        try has("show.json", "not json")
        await model.refresh()

        #expect(model.isLoaded)
        #expect(model.disk == .asLoaded)
        #expect(model.draft.personal.city == "Curitiba")
    }

    @Test func discardingIsImmediateAndBringsBackTheProblemsOfTheFile() async throws {
        try onDisk("v1", cv, problems: ["awards[1] is empty"])
        await model.refresh()
        let before = model.draft
        model.draft.personal.email = "ana"
        try onSave(["saved": false, "reason": "invalid", "problems": ["personal.email must be a real address"]])
        await model.save()
        #expect(model.problems.map(\.text) == ["Preencha um e-mail de verdade."])

        model.discardChanges()
        #expect(!model.hasChanges)
        #expect(model.draft.withoutBlankItems(except: []) == before.withoutBlankItems(except: []))
        #expect(model.problems.map(\.text) == ["O prêmio 2 está vazio."])
    }

    @Test func aRefusalIsOverWhenTheEditIsUndoneByHand() async throws {
        await model.refresh()
        model.draft.personal.email = "ana"
        try onSave(["saved": false, "reason": "invalid", "problems": ["personal.email must be a real address"]])
        await model.save()
        model.draft.personal.email = "an"
        #expect(model.problemCount == 1)

        model.draft.personal.email = "ana@souza.dev"
        #expect(model.problemCount == 0)
        #expect(model.refusal == nil)
    }

    @Test func aBlankItemOfTheFileIsSentBack() async throws {
        let file = with("certifications", ["", "Accessibility Specialist"])
        try onDisk("v1", file)
        await model.refresh()
        #expect(!model.isSpare(model.draft.certifications[0]))
        model.draft.personal.city = "Recife"
        #expect(model.hasChanges)
        model.draft.personal.city = "Curitiba"
        #expect(!model.hasChanges)

        try add("Tech Lead", to: \.titles)
        try onSave("v2", file)
        await model.save()
        #expect(try request().cv["certifications"] as? [String] == ["", "Accessibility Specialist"])
    }

    @Test func aRemovedItemComesBackWhereItWas() async throws {
        await model.refresh()
        let before = model.draft
        let position = before.experience[1]
        model.remove(position.id)
        #expect(model.notice == .removed(position.id, name: "Lumen Bank", before: before))
        #expect(model.hasChanges)

        model.undoRemoval()
        #expect(model.draft == before)
        #expect(model.notice == nil)
        #expect(!model.hasChanges)

        model.remove(position.id)
        model.draft.personal.city = "Recife"
        model.undoRemoval()
        #expect(model.draft.experience.count == before.experience.count - 1)
    }

    @Test func theNextItemTakesTheFocusOfTheRemovedOne() async {
        await model.refresh()
        let awards = model.draft.awards
        model.focus = ResumeField(.text, of: awards[0].id)
        model.remove(awards[0].id)
        #expect(model.focus == ResumeField(.text, of: awards[1].id))

        model.focus = ResumeField(.email)
        model.remove(awards[1].id)
        #expect(model.focus == ResumeField(.email))
    }

    @Test func theFocusInsideARemovedItemMovesToo() async {
        await model.refresh()
        let bullets = model.draft.experience[0].value.bullets
        model.focus = ResumeField(.text, of: bullets[0].value.skills[0].id)
        model.remove(bullets[0].id)

        #expect(model.focus == ResumeField(.text, of: bullets[1].id))
    }

    @Test func theItemClearedByTheUserIsGoneWhenAnotherIsEdited() async {
        await model.refresh()
        let awards = model.draft.awards
        model.focus = ResumeField(.text, of: awards[0].id)
        model.draft.awards[id: awards[0].id].text = ""
        #expect(model.draft.awards.count == awards.count)

        model.focus = ResumeField(.text, of: awards[1].id)
        #expect(model.draft.awards.map(\.id) == awards.dropFirst().map(\.id))
    }

    @Test func aClearedEntryStaysWhileOneOfItsTextsIsInUse() async throws {
        await model.refresh()
        let spare = try #require(model.draft.experience.last)
        model.focus = ResumeField(.text, of: spare.id)
        model.draft.experience[id: spare.id].company = "K"
        model.draft.experience[id: spare.id].company = ""
        model.focus = ResumeField(.text, of: model.draft.experience[id: spare.id].bullets.last?.id)
        #expect(model.draft.experience.contains { $0.id == spare.id })

        model.focus = nil
        #expect(!model.draft.experience.contains { $0.id == spare.id })
    }

    @Test func returnGoesOnToTheNextItemAndToANewOne() async throws {
        await model.refresh()
        let awards = model.draft.awards
        model.continueAfter(ResumeField(.text, of: awards[0].id))
        #expect(model.focus == ResumeField(.text, of: awards[1].id))

        model.continueAfter(ResumeField(.text, of: awards[1].id))
        #expect(model.focus == ResumeField(.text, of: awards[2].id))
        #expect(model.isSpare(awards[2]))
        model.continueAfter(ResumeField(.text, of: awards[2].id))
        #expect(model.focus == ResumeField(.text, of: awards[2].id))
    }

    @Test(arguments: [ResumeField.Place.document, .properties])
    func returnInAnEntryGoesOnToItsDetailsInTheSamePlace(_ place: ResumeField.Place) async {
        await model.refresh()
        let (positions, projects) = (model.draft.experience, model.draft.projects)
        model.continueAfter(ResumeField(.text, of: positions[1].id, in: place))
        #expect(model.focus == ResumeField(.title, of: positions[1].id, in: place))
        #expect(model.chosen == positions[1].id)

        let bullets = positions[1].value.bullets
        model.continueAfter(ResumeField(.text, of: bullets[0].id))
        #expect(model.focus == ResumeField(.text, of: bullets[1].id))

        model.continueAfter(ResumeField(.text, of: projects[0].id, in: place))
        #expect(model.focus == ResumeField(.role, of: projects[0].id, in: place))
    }

    @Test func returnGoesDownTheTextsOfTheDocument() async throws {
        await model.refresh()
        let (position, project, language) = (
            model.draft.experience[0], model.draft.projects[0], model.draft.languages[0],
        )
        model.continueAfter(ResumeField(.title, of: position.id))
        #expect(model.focus == ResumeField(.text, of: position.value.bullets[0].id))

        model.continueAfter(ResumeField(.role, of: project.id))
        #expect(model.focus == ResumeField(.summary, of: project.id))
        model.continueAfter(ResumeField(.summary, of: project.id))
        #expect(model.focus == ResumeField(.text, of: model.draft.projects[1].id))

        model.continueAfter(ResumeField(.level, of: language.id))
        #expect(model.focus == ResumeField(.text, of: model.draft.languages[1].id))
    }

    @Test func returnInTheLastDateGoesOnToWhatWasDone() async throws {
        await model.refresh()
        let position = model.draft.experience[2]
        #expect(!model.continueAfter(ResumeField(.location, of: position.id, in: .properties)))
        #expect(model.focus == nil)

        #expect(model.continueAfter(ResumeField(.end, of: position.id, in: .properties)))
        #expect(model.focus == ResumeField(.text, of: position.value.bullets.first?.id))
    }

    @Test func returnInASkillGoesOnToANewOne() async throws {
        await model.refresh()
        let skills = model.draft.skills
        model.focus = ResumeField(.text, of: skills[7].id, in: .properties)
        model.continueAfter(ResumeField(.text, of: skills[7].id, in: .properties))

        #expect(model.focus == ResumeField(.text, of: skills[8].id, in: .properties))
        #expect(model.chosen == skills[8].id)
        #expect(model.isSpare(skills[8]))
    }

    @Test func theFirstExperienceIsTheOneChosenAtFirst() async throws {
        await model.refresh()
        #expect(model.chosen == model.draft.experience[0].id)
        #expect(model.section == .experience)
        #expect(model.sought == nil)

        try onDisk("v2", with("experience", []))
        await model.refresh()
        #expect(model.chosen == nil)
    }

    @Test func theItemInUseIsTheOneChosen() async throws {
        await model.refresh()
        let (positions, skills) = (model.draft.experience, model.draft.skills)
        model.focus = ResumeField(.text, of: positions[2].id)
        #expect(model.chosen == positions[2].id)

        model.focus = ResumeField(.text, of: positions[0].value.bullets[0].value.skills[0].id)
        #expect(model.chosen == positions[0].id)

        model.focus = ResumeField(.text, of: model.draft.awards[0].id)
        #expect(model.chosen == positions[0].id)
        #expect(model.section == .awards)

        model.choose(skills[2].id)
        #expect(model.chosen == skills[2].id)
        #expect(model.section == .skills)
        #expect(model.focus == nil)

        model.focus = ResumeField(.email)
        #expect(model.chosen == nil)
        #expect(model.section == .personal)
    }

    @Test func aNeighborIsChosenWhenTheChosenItemIsRemoved() async throws {
        await model.refresh()
        let positions = model.draft.experience
        model.focus = ResumeField(.title, of: positions[1].id, in: .properties)
        model.removeCurrentItem()
        #expect(model.chosen == positions[2].id)
        #expect(model.focus == nil)

        model.removeCurrentItem()
        #expect(model.chosen == positions[0].id)

        model.choose(model.draft.languages[0].id)
        model.remove(positions[0].id)
        #expect(model.chosen == model.draft.languages[0].id)
    }

    @Test func anUndoneRemovalIsChosenAndComesIntoView() async throws {
        await model.refresh()
        let positions = model.draft.experience
        model.choose(positions[2].id)
        model.removeCurrentItem()
        model.undoRemoval()

        #expect(model.chosen == positions[2].id)
        #expect(model.sought == .item(positions[2].id))
    }

    @Test func theKeyboardMovesTheItemInUseOrTheChosenOne() async throws {
        await model.refresh()
        let (positions, titles) = (model.draft.experience, model.draft.titles)
        model.moveCurrentItem(by: 1)
        #expect(model.draft.experience.prefix(2).map(\.id) == [positions[1].id, positions[0].id])
        #expect(model.sought == .item(positions[0].id))

        model.focus = ResumeField(.text, of: titles[0].id)
        model.moveCurrentItem(by: 1)
        #expect(model.draft.titles.prefix(2).map(\.id) == [titles[1].id, titles[0].id])

        model.focus = ResumeField(.summary)
        model.removeCurrentItem()
        #expect(model.notice == nil)
    }

    @Test func openingTheSkillsStartsANewOne() async {
        await model.refresh()
        model.show(.skills)

        #expect(model.section == .skills)
        #expect(model.focus == ResumeField(.text, of: model.draft.skills.last?.id, in: .properties))
        #expect(model.sought == model.draft.skills.last.map { .item($0.id) })
    }

    @Test func whatIsAskedForComesIntoView() async throws {
        await model.refresh()
        let position = model.draft.experience[1]
        model.show(.education)
        #expect(model.section == .education)
        #expect(model.sought == .section(.education))
        #expect(model.chosen == model.draft.experience[0].id)

        model.show(ResumeSpot(section: .experience, entry: position.id))
        #expect(model.sought == .item(position.id))
        #expect(model.chosen == position.id)

        let email = ResumeSpot(section: .personal, field: ResumeField(.email))
        model.show(email)
        model.sought = nil
        model.show(email)
        #expect(model.sought == .field(ResumeField(.email)))

        model.focus = ResumeField(.city, in: .properties)
        #expect(model.sought == .section(.personal))
    }

    @Test func aSkillThatJobsAskForIsAddedOnce() async throws {
        await model.refresh()
        let status = try quietStatus(["missing_skills": [
            ["name": "Kotlin", "jobs": 12], ["name": "swift", "jobs": 3], ["name": "SPM", "jobs": 1],
        ]])
        #expect(model.missing(status.missingSkills).map(\.jobsText) == ["12 vagas", "1 vaga"])

        model.addSkill("Kotlin")
        let kotlin = model.draft.skills[8]
        #expect(kotlin.value.name == "Kotlin")
        #expect(model.chosen == kotlin.id)
        #expect(model.sought == .item(kotlin.id))
        #expect(model.missing(status.missingSkills).map(\.name) == ["SPM"])
        #expect(model.hasChanges)
    }

    @Test func aFullNameLeftEmptyIsNoFullName() async throws {
        await model.refresh()
        model.focus = ResumeField(.fullName)
        model.draft.personal.fullName = ""
        #expect(model.draft.personal.fullName.isEmpty)

        model.focus = nil
        #expect(model.draft.personal.fullName == "Ana Souza")
        #expect(model.draft.personal.name == nil)
    }
}
