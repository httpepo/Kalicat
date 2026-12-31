import CoreGraphics
import Foundation
@testable import KalicoCore
import Testing

struct FullNameTests {
    private func person(_ first: String?, _ last: String?, name: String? = nil) -> Resume.Personal {
        var person = Resume.Personal()
        (person.firstName, person.lastName, person.name) = (first, last, name)
        return person
    }

    @Test func theNameIsTheFullOneOrTheFirstAndTheLast() {
        #expect(person("Ana", "Prado").fullName == "Ana Prado")
        #expect(person("Ana", nil).fullName == "Ana")
        #expect(person(nil, nil).fullName.isEmpty)
        #expect(person("Ana", "Prado", name: "Ana B. Prado").fullName == "Ana B. Prado")
    }

    @Test(arguments: [
        ("Ana Prada", "Ana", "Prada"), ("Anna Prado", "Anna", "Prado"), ("Ana ", "Ana", nil), ("Ana", "Ana", nil),
        ("", nil, nil), ("Bia Lima Souza", "Bia", "Lima Souza"),
    ] as [(String, String?, String?)])
    func editingTheNameChangesTheFirstAndTheLast(_ text: String, _ first: String?, _ last: String?) {
        var ana = person("Ana", "Prado")
        ana.fullName = text

        #expect(ana == person(first, last))
    }

    @Test func aFirstNameOfTwoWordsStaysWhole() {
        var ana = person("Ana Maria", "Prado")
        ana.fullName = "Ana Maria Prado Lima"
        #expect(ana == person("Ana Maria", "Prado Lima"))

        ana.fullName = "Ana Marta Prado Lima"
        #expect(ana == person("Ana Marta", "Prado Lima"))
    }

    @Test func aNameTypedLetterByLetterEndsRight() {
        var person = Resume.Personal()
        let name = "Ana Maria Prado"
        for count in 1 ... name.count {
            person.fullName = String(name.prefix(count))
        }

        #expect(person == self.person("Ana", "Maria Prado"))
    }

    @Test func aFullNameOfTheFileIsTheOneThatChanges() {
        var ana = person("Ana", "Prado", name: "Ana B. Prado")
        ana.fullName = "Ana Beatriz Prado"
        #expect(ana == person("Ana", "Prado", name: "Ana Beatriz Prado"))

        ana.fullName = ""
        #expect(ana == person("Ana", "Prado", name: ""))
    }

    @Test func theFirstAndTheLastFollowAFullNameThatIsBoth() {
        var ana = person("Ana", "Prado", name: "Ana Prado")
        for text in ["Ana Prad", "Ana Pra", "Ana ", "Ana", "Ana ", "Ana L", "Ana Li", "Ana Lima"] {
            ana.fullName = text
        }
        #expect(ana == person("Ana", "Lima", name: "Ana Lima"))
    }

    @Test func aNewNameTypedFromNothingIsAlsoTheFirstAndTheLast() {
        var ana = person("Ana", "Prado", name: "Ana B. Prado")
        ana.fullName = ""
        for count in 1 ... "Bia Lima".count {
            ana.fullName = String("Bia Lima".prefix(count))
        }
        #expect(ana == person("Bia", "Lima", name: "Bia Lima"))
    }
}

struct LinkTextTests {
    @Test(arguments: [
        ("https://www.linkedin.com/in/ana", "linkedin.com/in/ana"), ("https://github.com/ana", "github.com/ana"),
        ("http://ana.dev", "http://ana.dev"), ("ana.dev", "ana.dev"), ("www.ana.dev", "www.ana.dev"), (nil, ""),
        ("https://www.ana.dev", "www.ana.dev"), ("https://www.github.com/ana", "github.com/ana"),
    ] as [(String?, String)])
    func aLinkIsShownWithoutItsStartAndKeepsIt(_ link: String?, _ text: String) {
        var link = link
        let before = link
        #expect(link.linkText == text)

        link.linkText = text
        #expect(link == before)
    }

    @Test(arguments: [
        ("https://www.linkedin.com/in/ana", "linkedin.com/in/bia", "https://www.linkedin.com/in/bia"),
        ("https://www.linkedin.com/in/ana", "https://linkedin.com/in/bia", "https://linkedin.com/in/bia"),
        ("https://www.linkedin.com/in/ana", "www.linkedin.com/in/bia", "https://www.linkedin.com/in/bia"),
        ("http://ana.dev", "ana.dev", "https://ana.dev"), ("ana.dev", "bia.dev", "bia.dev"),
        (nil, "ana.dev", "https://ana.dev"), ("https://ana.dev", "", nil),
        ("https://www.linkedin.com/in/ana", "ana.dev", "https://ana.dev"),
        ("https://www.ana.dev", "bia.dev", "https://bia.dev"),
        ("https://github.com/ana", "github.com/bia", "https://github.com/bia"),
    ] as [(String?, String, String?)])
    func anEditedLinkIsWhole(_ link: String?, _ typed: String, _ whole: String?) {
        var link = link
        link.linkText = typed

        #expect(link == whole)
    }

    @Test func aLinkTypedWithItsStartEndsAsTyped() {
        var link: String?
        let typed = "https://www.ana.dev"
        for count in 1 ... typed.count {
            link.linkText = String(typed.prefix(count))
        }

        #expect(link == typed)
    }
}

struct NamesTextTests {
    private func names(_ texts: String...) -> [Item<Resume.Line>] {
        texts.map { text in
            var line = Resume.Line()
            line.text = text
            return Item(line)
        }
    }

    @Test func theNamesAreOneTextWithCommas() {
        #expect(names("SPM", "SwiftPM", "").namesText == "SPM, SwiftPM")
        #expect(names("").namesText.isEmpty)
    }

    @Test(arguments: [
        ("SPM", ["SPM"]), ("SPM,", ["SPM"]), ("SPM, SwiftPM", ["SPM", "SwiftPM"]), ("SPM,SwiftPM", ["SPM", "SwiftPM"]),
        (" SPM ,, SwiftPM ", ["SPM", "SwiftPM"]), ("", []), (" , ", []), ("A, A", ["A", "A"]),
    ])
    func theTextIsReadAsNames(_ text: String, _ expected: [String]) {
        var list = names("SPM")
        list.namesText = text

        #expect(list.map(\.value.text) == expected)
        #expect(Set(list.map(\.id)).count == expected.count)
    }

    @Test func aNameThatStaysIsTheSameItem() {
        var list = names("SPM", "SwiftPM")
        let ids = list.map(\.id)
        list.namesText = "SwiftPM, Packages, SPM"

        #expect([list[0].id, list[2].id] == [ids[1], ids[0]])
    }
}

struct YearsPhraseTests {
    @Test(arguments: [(8, "8 anos"), (2.5, "2,5 anos"), (1, "1 ano"), (nil, nil)] as [(Double?, String?)])
    func theYearsOfASkillAreInWords(_ years: Double?, _ phrase: String?) {
        var skill = Resume.Skill()
        skill.years = years

        #expect(skill.yearsPhrase == phrase)
    }

    @Test func aTextThatIsNotANumberChangesNothing() {
        var years: Double? = 8
        years.yearsText = "8 anos"
        #expect(years == 8)

        years.yearsText = "3"
        #expect(years == 3)
        years.yearsText = ""
        #expect(years == nil)
    }
}

struct PeriodTests {
    @Test(arguments: [
        ("Jan 2022", "Present", "Jan 2022 to Present"), ("Mar 2022", nil, "Mar 2022 to present"), (nil, "2016", "2016"),
        (nil, nil, nil),
    ] as [(String?, String?, String?)])
    func thePeriodIsAsWritten(_ start: String?, _ end: String?, _ period: String?) {
        #expect(Resume.period(from: start, to: end) == period)
    }
}

struct RemovedTextTests {
    @Test @MainActor func aLongNameIsCut() {
        #expect(ResumeModel.removedText("Combine") == "Você removeu Combine.")
        #expect(ResumeModel.removedText("Mobile Engineer (iOS)") == "Você removeu Mobile Engineer (iOS).")
        #expect(ResumeModel.removedText("Shipped a widget.") == "Você removeu Shipped a widget.")
        #expect(ResumeModel.removedText(String(repeating: "a", count: 90)).count == "Você removeu …".count + 60)
    }
}

struct SectionMarkTests {
    @Test func aChosenSectionStaysMarkedUntilTheUserScrollsAway() {
        var mark = SectionMark()
        let before = mark.follows(10)
        mark.head(to: 900)
        let after = [300, 900, 850, 1000, 700, 890].map { mark.follows($0) }

        #expect(before)
        #expect(after == [false, false, false, false, true, true])
    }

    @Test func aScrollThatIsStoppedOnTheWayStaysWhereItStopped() {
        var mark = SectionMark()
        mark.head(to: 900)
        let onTheWay = mark.follows(400)
        mark.rest(at: 400)
        let after = [450, 560].map { mark.follows($0) }
        mark.rest(at: 560)
        let later = mark.follows(561)

        #expect(!onTheWay)
        #expect(after == [false, true])
        #expect(later)
    }
}

struct ResumeScrollTests {
    private let tops: [ResumeSection: CGFloat] = [
        .personal: 0, .summary: 130, .skills: 310, .experience: 470, .projects: 1000, .education: 1180, .awards: 1290,
        .volunteering: 1370, .languages: 1480, .certifications: 1590,
    ]

    private func section(at offset: CGFloat, viewport: CGFloat = 840, content: CGFloat = 1700) -> ResumeSection {
        ResumeScroll(offset: offset, viewport: viewport, content: content).section(among: tops)
    }

    @Test func theFirstSectionIsAtTheTopAndTheLastAtTheEnd() {
        #expect(section(at: 0) == .personal)
        #expect(section(at: 860) == .certifications)
        #expect(section(at: -40) == .personal)
        #expect(section(at: 900) == .certifications)
    }

    @Test func everySectionComesIntoViewInOrder() {
        let seen = stride(from: 0, through: 860, by: 1).map { section(at: CGFloat($0)) }
        let order = seen.reduce(into: [ResumeSection]()) { order, section in
            if order.last != section {
                order.append(section)
            }
        }

        #expect(order == ResumeSection.allCases)
    }

    @Test func whatIsVisibleDoesNotMoveTheDocument() {
        let scroll = ResumeScroll(offset: 100, viewport: 800, content: 3000)

        #expect(scroll.offset(showing: CGRect(x: 0, y: 100, width: 10, height: 800)) == 100)
        #expect(scroll.offset(showing: CGRect(x: 0, y: 500, width: 10, height: 20)) == 100)
    }

    @Test func whatIsOutOfViewComesInWithSomeRoom() {
        let scroll = ResumeScroll(offset: 1000, viewport: 800, content: 3000)

        #expect(scroll.offset(showing: CGRect(x: 0, y: 980, width: 10, height: 40)) == 940)
        #expect(scroll.offset(showing: CGRect(x: 0, y: 1790, width: 10, height: 40)) == 1070)
        #expect(scroll.offset(showing: CGRect(x: 0, y: 10, width: 10, height: 20)) == 0)
        #expect(scroll.offset(showing: CGRect(x: 0, y: 2970, width: 10, height: 20)) == 2200)
        #expect(scroll.offset(showing: CGRect(x: 0, y: 1500, width: 10, height: 900)) == 1460)
    }

    @Test func aSectionStartsAtTheTopWhenThereIsRoom() {
        let scroll = ResumeScroll(offset: 0, viewport: 800, content: 3000)

        #expect(scroll.offset(startingAt: 500) == 500)
        #expect(scroll.offset(startingAt: 2900) == 2200)
        #expect(ResumeScroll(offset: 0, viewport: 800, content: 300).offset(startingAt: 200) == 0)
    }

    @Test func aResumeThatFitsIsAtItsFirstSection() {
        #expect(section(at: 0, viewport: 1700, content: 1700) == .personal)
        #expect(ResumeScroll(offset: 0, viewport: 0, content: 0).section(among: [:]) == .personal)
    }
}
