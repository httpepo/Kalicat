import Foundation
@testable import KalicoCore
import Testing

struct ResumeProblemTests {
    private func messagesOfTheEngine() throws -> [String] {
        let file = Golden.repository.appending(path: "internal/config/mastercv.go")
        let source = try String(contentsOf: file, encoding: .utf8)
        let start = try #require(source.range(of: "func (cv *MasterCV) problems() []string {"))
        let end = try #require(source.range(of: "\n}\n", range: start.upperBound ..< source.endIndex))
        return source[start.upperBound ..< end.lowerBound].matches(of: /v\.addf\("((?:[^"\\]|\\.)*)"/).map { match in
            String(match.1).replacing("%d", with: "0").replacing("%q", with: "\"Swift 6\"")
        }
    }

    @Test func everyMessageOfTheEngineIsInPortugueseAndPointsSomewhere() throws {
        let messages = try messagesOfTheEngine()
        let resume = try goldenResume()

        #expect(messages.count == 14)
        for message in messages {
            let problem = ResumeProblem(message, in: resume)
            #expect(problem.text != message, "\(message)")
            #expect(problem.spot != nil, "\(message)")
            #expect(problem.spot?.section == .skills || problem.spot?.field != nil, "\(message)")
        }
    }

    @Test func theItemIsNamedInWordsAndByItsPlace() throws {
        let resume = try goldenResume()
        let texts = [
            "personal.name (or first_name/last_name) must be filled in": "Preencha seu nome.",
            "personal.email must be a real address": "Preencha um e-mail de verdade.",
            "at least one skill is required": "Adicione pelo menos uma habilidade.",
            "skills[3].name is empty": "A habilidade 4 está sem nome.",
            #"skill "SwiftUI" is listed twice"#: "A habilidade SwiftUI aparece duas vezes.",
            "projects[0] needs name and summary": "O projeto Tide Table precisa de nome e resumo.",
            "projects[1].url must start with https://":
                "O link do projeto Pão de Queijo Timer precisa começar com https://.",
            "experience[1] needs company and title": "A experiência Lumen Bank precisa de empresa e cargo.",
            "experience[0].bullets[2] is empty": "Em Vela Robotics, o item 3 está vazio.",
            "experience[0].bullets[2] still has <placeholders>":
                "Em Vela Robotics, o item 3 ainda tem um trecho entre < e > para preencher.",
            "awards[1] is empty": "O prêmio 2 está vazio.",
            "awards[1] still has <placeholders>": "O prêmio 2 ainda tem um trecho entre < e > para preencher.",
            "volunteering[0] needs role and organization":
                "O voluntariado Organizer precisa de função e organização.",
            "volunteering[0] still has <placeholders>":
                "O voluntariado 1 ainda tem um trecho entre < e > para preencher.",
        ]

        for (message, text) in texts {
            #expect(ResumeProblem(message, in: resume).text == text)
        }
    }

    @Test func aProblemPointsToTheFieldThatIsWrong() throws {
        var resume = try goldenResume()
        let position = resume.experience[1]
        let bullet = position.value.bullets[2]
        let project = resume.projects[1]
        let role = resume.volunteering[0]

        #expect(ResumeProblem("experience[1].bullets[2] is empty", in: resume).spot == ResumeSpot(
            section: .experience, entry: position.id, field: ResumeField(.text, of: bullet.id),
        ))
        #expect(ResumeProblem("projects[1].url must start with https://", in: resume).spot == ResumeSpot(
            section: .projects, entry: project.id, field: ResumeField(.url, of: project.id, in: .properties),
        ))
        #expect(ResumeProblem("skills[3].name is empty", in: resume).spot == ResumeSpot(
            section: .skills, entry: resume.skills[3].id,
            field: ResumeField(.text, of: resume.skills[3].id, in: .properties),
        ))
        #expect(ResumeProblem("personal.email must be a real address", in: resume).spot == ResumeSpot(
            section: .personal, field: ResumeField(.email),
        ))

        resume.volunteering[0].value.organization = "<local meetup>"
        #expect(ResumeProblem("volunteering[0] still has <placeholders>", in: resume).spot?.field
            == ResumeField(.organization, of: role.id))
    }

    @Test func aProblemNamesOnlyThePartThatIsMissing() throws {
        var resume = try goldenResume()
        let ids = (resume.experience[1].id, resume.projects[1].id, resume.volunteering[0].id)
        resume.experience[1].value.title = ""
        resume.projects[1].value.summary = " "
        resume.volunteering[0].value.organization = ""
        let one = [
            ResumeProblem("experience[1] needs company and title", in: resume),
            ResumeProblem("projects[1] needs name and summary", in: resume),
            ResumeProblem("volunteering[0] needs role and organization", in: resume),
        ]
        #expect(one.map(\.text) == [
            "A experiência Lumen Bank precisa de cargo.", "O projeto Pão de Queijo Timer precisa de resumo.",
            "O voluntariado Organizer precisa de organização.",
        ])
        #expect(one.map(\.spot?.field) == [
            ResumeField(.title, of: ids.0), ResumeField(.summary, of: ids.1), ResumeField(.organization, of: ids.2),
        ])

        resume.experience[1].value.company = ""
        let both = ResumeProblem("experience[1] needs company and title", in: resume)
        #expect(both.text == "A experiência 2 precisa de empresa e cargo.")
        #expect(both.spot?.field == ResumeField(.text, of: ids.0))
    }

    @Test func theSecondOfTwoSkillsWithOneNameIsTheOneToFix() throws {
        var resume = try goldenResume()
        resume.skills[5].value.name = #"C "sharp" \ é"#
        resume.skills[7].value.name = #"C "sharp" \ é"#
        let problem = ResumeProblem(#"skill "C \"sharp\" \\ é" is listed twice"#, in: resume)

        #expect(problem.text == #"A habilidade C "sharp" \ é aparece duas vezes."#)
        #expect(problem.spot?.field == ResumeField(.text, of: resume.skills[7].id, in: .properties))
    }

    @Test(arguments: [
        "line 14: cannot unmarshal !!str `abc` into float64", "line 9: field fone not found in type config.Personal",
        "awards[1] is a new complaint", "experience[0].bullets[1] is a new complaint", "",
    ])
    func anUnknownMessageIsShownAsItIs(_ message: String) throws {
        let problem = try ResumeProblem(message, in: goldenResume())

        #expect(problem.text == message)
        #expect(problem.spot == nil)
    }

    @Test func anIndexOutsideTheResumeStillNamesTheSection() {
        let problem = ResumeProblem("experience[7].bullets[1] is empty", in: Resume())

        #expect(problem.text == "Em 8, o item 2 está vazio.")
        #expect(problem.spot == ResumeSpot(section: .experience))
    }
}
