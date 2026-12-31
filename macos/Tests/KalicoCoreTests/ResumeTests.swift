import Foundation
@testable import KalicoCore
import Testing

func goldenResume() throws -> Resume {
    try ResumeReport.decode(Golden.data("cv")).resume
}

private func object(_ data: Data) throws -> [String: Any] {
    try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
}

private func resume(_ cv: [String: Any]) throws -> Resume {
    let empty = ["titles", "skills", "experience", "education", "awards", "volunteering", "languages",
                 "certifications", "projects"].reduce(into: ["personal": ["links": [:]]] as [String: Any]) { cv, list in
        cv[list] = []
    }
    let report: [String: Any] = [
        "schema": 1, "version": "v1", "problems": [], "cv": empty.merging(cv) { _, new in new },
    ]
    return try ResumeReport.decode(JSONSerialization.data(withJSONObject: report)).resume
}

struct ResumeTests {
    @Test func theResumeOfTheEngineComesBackAsItWas() throws {
        let cv = try #require(object(Golden.data("cv"))["cv"] as? NSDictionary)

        #expect(try object(EngineJSON.encode(goldenResume())) as NSDictionary == cv)
    }

    @Test(arguments: [
        " led by spaces ", "ends in a break\n", "two\n\nparagraphs", "a\ttab", "\"quoted\" and \\ back",
        "Sa\u{303}o Paulo", "S\u{E3}o Paulo", "🌊👩‍💻", "https://souza.dev/a b?c=1&d=<e>", "", " ",
    ])
    func aTextComesBackByteForByte(_ text: String) throws {
        let cv: [String: Any] = [
            "titles": [text], "awards": [text, text], "summary": "x" + text,
            "skills": [["name": text, "aliases": [text]]],
            "experience": [["company": text, "title": text, "bullets": [["text": text, "skills": [text]]]]],
        ]
        let back = try object(EngineJSON.encode(resume(cv)))
        let texts = try #require(back["titles"] as? [String]) + #require(back["awards"] as? [String])
            + [String(#require(back["summary"] as? String).dropFirst())]

        #expect(texts.map { Array($0.utf8) } == Array(repeating: Array(text.utf8), count: 4))
        #expect(back["skills"] as? NSArray == cv["skills"] as? NSArray)
        #expect(back["experience"] as? NSArray == cv["experience"] as? NSArray)
    }

    @Test func anEmptyResumeStillHasEveryList() throws {
        let back = try object(EngineJSON.encode(Resume()))
        let golden = try #require(object(Golden.data("cv"))["cv"] as? [String: Any])
        let lists = golden.filter { $0.value is [Any] }.keys

        #expect(back["personal"] as? NSDictionary == ["links": [:]])
        #expect(lists.count == 9)
        for list in lists {
            #expect(back[list] as? NSArray == [], "\(list)")
        }
        #expect(back.count == lists.count + 1)
    }

    @Test func anOptionalTextThatIsClearedIsGoneAgain() throws {
        var resume = Resume()
        resume.personal.phone.orEmpty = "+55 41 90000-0000"
        #expect(resume.personal.phone == "+55 41 90000-0000")

        resume.personal.phone.orEmpty = ""
        #expect(resume == Resume())
    }

    @Test func equalItemsAreDifferentItems() throws {
        let resume = try resume(["awards": ["Finalist", "Finalist"]])

        #expect(resume.awards[0].value == resume.awards[1].value)
        #expect(resume.awards[0] != resume.awards[1])
    }
}

struct ResumeEditTests {
    private let twins = ["awards": ["Finalist", "Finalist", "Winner"]]

    @Test func editingOneOfTwoEqualItemsLeavesTheOther() throws {
        var resume = try resume(twins)
        let second = resume.awards[1].id
        resume.awards[id: second].text = "Finalist 2025"

        #expect(resume.awards.map(\.value.text) == ["Finalist", "Finalist 2025", "Winner"])
    }

    @Test func movingFollowsTheItemAndNotItsText() throws {
        var resume = try resume(twins)
        let ids = resume.awards.map(\.id)
        resume.move(ids[0], by: 1)
        #expect(resume.awards.map(\.id) == [ids[1], ids[0], ids[2]])

        resume.move(ids[0], to: 2)
        #expect(resume.awards.map(\.id) == [ids[1], ids[2], ids[0]])
    }

    @Test func aMoveStopsAtTheEndsOfTheList() throws {
        var resume = try resume(twins)
        let ids = resume.awards.map(\.id)
        resume.move(ids[0], by: -1)
        resume.move(ids[2], by: 1)
        resume.move(ids[2], to: 9)

        #expect(resume.awards.map(\.id) == ids)
    }

    @Test func removingTakesOnlyThatItem() throws {
        var resume = try resume(twins)
        let ids = resume.awards.map(\.id)
        resume.remove(ids[1])

        #expect(resume.awards.map(\.id) == [ids[0], ids[2]])
    }

    @Test func everyListOfTheResumeCanBeReordered() throws {
        let golden = try goldenResume()
        var visited = 0
        var copy = golden
        var search = ListCount()
        copy.visitLists(&search)
        for list in search.lists where list.count > 1 {
            var resume = golden
            resume.move(list[0], to: 1)
            var after = ListCount()
            resume.visitLists(&after)
            #expect(after.lists.contains([list[1], list[0]] + list.dropFirst(2)))
            visited += 1
        }

        #expect(visited == 18)
        #expect(try listsInJSON(#require(object(Golden.data("cv"))["cv"])) == search.lists.count)
    }

    private func listsInJSON(_ value: Any) -> Int {
        switch value {
        case let list as [Any]: 1 + list.map(listsInJSON).reduce(0, +)
        case let object as [String: Any]: object.values.map(listsInJSON).reduce(0, +)
        default: 0
        }
    }

    @Test func aLateEditOfARemovedItemIsIgnored() throws {
        var resume = try resume(twins)
        let removed = resume.awards[2].id
        resume.remove(removed)
        resume.awards[id: removed].text = "Winner"

        #expect(resume.awards.map(\.value.text) == ["Finalist", "Finalist"])
    }
}

private struct ListCount: ItemListVisitor {
    var lists: [[ItemID]] = []

    mutating func visit(_ list: inout [Item<some ItemValue>], in _: ResumeSection, of _: ItemID?) {
        lists.append(list.map(\.id))
    }
}

struct BlankItemTests {
    @Test func anItemWithAnyOfItsFieldsIsNotBlank() throws {
        let golden = try #require(object(Golden.data("cv"))["cv"] as? [String: Any])
        var resume = Resume()
        resume.skills = [Item()]
        resume.experience = [Item()]
        resume.education = [Item()]
        resume.volunteering = [Item()]
        resume.languages = [Item()]
        resume.projects = [Item()]
        #expect(resume.blankItems.count == 6)

        let blanks = try object(EngineJSON.encode(resume)).compactMapValues { ($0 as? [[String: Any]])?.first }
        #expect(blanks.count == 6)
        for (list, blank) in blanks {
            let items = try #require(golden[list] as? [[String: Any]])
            let filled = items.map { $0.filter { ($0.value as? [Any])?.isEmpty != true } }
            for (field, content) in filled.reduce([:], { $0.merging($1) { first, _ in first } }) {
                let item = blank.merging([field: content]) { _, new in new }
                #expect(try KalicoCoreTests.resume([list: [item]]).blankItems.isEmpty, "\(list).\(field)")
            }
        }
    }

    @Test func spacesAloneAreBlank() throws {
        let resume = try resume(["awards": ["", "  \n", "x"], "skills": [["name": " ", "aliases": [" "]]]])

        #expect(resume.withoutBlankItems(except: []).awards.map(\.value.text) == ["x"])
        #expect(resume.withoutBlankItems(except: []).skills.isEmpty)
        #expect(resume.blankItems.count == 4)
    }

    @Test func everyListEndsWithOneBlankItem() throws {
        let golden = try goldenResume()
        let spared = golden.withOneSpareItemInEachList(besides: [], editing: [])
        var search = ListEnds()
        var copy = spared
        copy.visitLists(&search)

        #expect(search.blanksInEachList.allSatisfy { $0 == 1 })
        #expect(search.endsAreBlank)
        #expect(spared.withoutBlankItems(except: []) == golden)
        #expect(spared.withOneSpareItemInEachList(besides: [], editing: []) == spared)
    }

    @Test func aBlankItemOfTheFileIsNotTheSpareOne() throws {
        let resume = try resume(["awards": ["Winner", ""]])
        let kept = resume.blankItems
        let spared = resume.withOneSpareItemInEachList(besides: kept, editing: [])

        #expect(spared.awards.map(\.value.text) == ["Winner", "", ""])
        #expect(spared.withoutBlankItems(except: kept) == resume)
    }

    @Test func anItemClearedWhileEditingStaysUntilTheEditingEnds() throws {
        var resume = try resume(["awards": ["One", "Two", ""]])
        let first = resume.awards[0].id
        resume.awards[id: first].text = ""

        let during = resume.withOneSpareItemInEachList(besides: [], editing: [first])
        let after = resume.withOneSpareItemInEachList(besides: [], editing: [])
        #expect(during.awards.map(\.value.text) == ["", "Two", ""])
        #expect(after.awards.map(\.value.text) == ["Two", ""])
    }

    @Test func theBlankItemAtTheEndDoesNotMoveNorLetOthersPast() throws {
        var resume = try resume(["awards": ["One", "Two", ""]])
        let ids = resume.awards.map(\.id)
        resume.move(ids[2], by: -1)
        resume.move(ids[1], by: 1)

        #expect(resume.awards.map(\.id) == ids)
    }
}

private struct ListEnds: ItemListVisitor {
    var blanksInEachList: [Int] = []
    var endsAreBlank = true

    mutating func visit(_ list: inout [Item<some ItemValue>], in _: ResumeSection, of _: ItemID?) {
        blanksInEachList.append(list.count(where: \.isBlank))
        endsAreBlank = endsAreBlank && list.last?.isBlank == true
    }
}

struct ItemDragTests {
    private let rows = [
        CGRect(x: 0, y: 0, width: 400, height: 40), CGRect(x: 0, y: 40, width: 400, height: 100),
        CGRect(x: 0, y: 140, width: 400, height: 40),
    ]
    private let line = [
        CGRect(x: 0, y: 0, width: 50, height: 20), CGRect(x: 60, y: 0, width: 200, height: 20),
        CGRect(x: 0, y: 26, width: 80, height: 20),
    ]

    private func destination(
        _ dragged: Int, _ x: CGFloat, _ y: CGFloat, _ arrangement: ItemDrag.Arrangement = .rows,
    ) -> Int {
        ItemDrag.destination(
            of: dragged, at: CGPoint(x: x, y: y), among: arrangement == .rows ? rows : line, arrangement,
        )
    }

    @Test func aRowMovesWhenItPassesTheMiddleOfAnother() {
        #expect(destination(0, 10, 89) == 0)
        #expect(destination(0, 10, 91) == 1)
        #expect(destination(0, 10, 161) == 2)
        #expect(destination(2, 10, 91) == 2)
        #expect(destination(2, 10, 89) == 1)
        #expect(destination(2, 10, -30) == 0)
    }

    @Test func aRowDoesNotMoveBackWhereItCameFrom() {
        let after = [rows[1].offsetBy(dx: 0, dy: -40), rows[0].offsetBy(dx: 0, dy: 100), rows[2]]

        #expect(ItemDrag.destination(of: 1, at: CGPoint(x: 10, y: 91), among: after, .rows) == 1)
    }

    @Test func aTokenMovesInItsLineAndToTheNextOne() {
        #expect(destination(0, 150, 10, .line) == 0)
        #expect(destination(0, 170, 10, .line) == 1)
        #expect(destination(0, 60, 36, .line) == 2)
        #expect(destination(2, 150, 10, .line) == 1)
        #expect(destination(2, 10, 10, .line) == 0)
    }
}

struct YearsTextTests {
    @Test(arguments: [
        ("8", 8.0), ("2,5", 2.5), ("2.5", 2.5), ("12", 12), ("8,", 8), ("0,5", 0.5), ("", nil), ("0", nil), ("0,", nil),
    ])
    func aNumberIsReadWhileItIsTyped(_ text: String, _ years: Double?) {
        #expect(YearsText(text)?.years == years)
        #expect(YearsText(text) != nil)
    }

    @Test(arguments: ["8 anos", "a", "-1", "123", "2,55", "1.2.3", " "])
    func otherTextIsRefused(_ text: String) {
        #expect(YearsText(text) == nil)
    }

    @Test func aNumberIsShownInFull() {
        let brazil = Locale(identifier: "pt_BR")
        let texts = [nil, 8, 2.5, 2.25, 100, 1234.5, 2.0001].map { YearsText.text($0, locale: brazil) }

        #expect(texts == ["", "8", "2,5", "2,25", "100", "1234,5", "2,0001"])
        #expect(YearsText.text(2.5, locale: Locale(identifier: "en_US")) == "2.5")
    }

    @Test(arguments: [("8", 8.0), ("12", 12), ("", nil), ("0", nil)])
    func wholeYearsAreRead(_ text: String, _ years: Double?) {
        #expect(YearsText(text, isWhole: true) != nil)
        #expect(YearsText(text, isWhole: true)?.years == years)
    }

    @Test(arguments: ["2,5", "2.5", "2,", "2.", "123", "a"])
    func aFractionIsRefusedWhereOnlyWholeYearsAreKept(_ text: String) {
        #expect(YearsText(text, isWhole: true) == nil)
    }

    @Test func wholeYearsAreEditedLikeTheOthers() {
        var years: Int? = 8
        #expect(years.years == 8)

        years.years = 7
        #expect(years == 7)
        years.years = nil
        #expect(years == nil)
    }
}
