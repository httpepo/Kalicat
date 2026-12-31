import Foundation

public struct ResumeProblem: Equatable, Sendable {
    public let text: String
    public let spot: ResumeSpot?

    init(_ message: String, in resume: Resume) {
        let known = Self.about(message, resume) ?? Self.aboutAnItem(message, resume)
        text = known?.text ?? message
        spot = known?.spot
    }

    static func section(in report: String) -> ResumeSection? {
        report.split(separator: /master_cv\.yaml: |; |\n/).lazy
            .compactMap { ResumeProblem(String($0), in: Resume()).spot?.section }
            .first
    }
}

extension ResumeProblem {
    private typealias Known = (text: String, spot: ResumeSpot)

    private static let placeholder = "ainda tem um trecho entre < e > para preencher"

    private static func about(_ message: String, _ resume: Resume) -> Known? {
        switch message {
        case "personal.name (or first_name/last_name) must be filled in":
            return ("Preencha seu nome.", ResumeSpot(section: .personal, field: ResumeField(.fullName)))
        case "personal.email must be a real address":
            return ("Preencha um e-mail de verdade.", ResumeSpot(section: .personal, field: ResumeField(.email)))
        case "at least one skill is required":
            return ("Adicione pelo menos uma habilidade.", ResumeSpot(section: .skills))
        default:
            guard
                let quoted = message.wholeMatch(of: /skill (".*") is listed twice/)?.1,
                let name = try? JSONDecoder().decode(String.self, from: Data(quoted.utf8))
            else { return nil }
            let skill = resume.skills.last { $0.value.name == name }
            return (
                "A habilidade \(name) aparece duas vezes.",
                ResumeSpot(section: .skills, field: skill.map { ResumeField(.text, of: $0.id, in: .properties) }),
            )
        }
    }

    private static func aboutAnItem(_ message: String, _ resume: Resume) -> Known? {
        guard
            let match = message.wholeMatch(of: /(\w+)\[(\d+)\](?:\.(\w+)(?:\[(\d+)\])?)? (.+)/),
            let index = Int(match.2)
        else { return nil }
        switch (match.1, match.3, match.5) {
        case ("skills", "name", "is empty"):
            let skill = Entry(resume.skills, index)
            return ("A habilidade \(skill.number) está sem nome.", skill.spot(.skills, in: .properties))
        case ("projects", nil, "needs name and summary"):
            let project = Entry(resume.projects, index)
            let missing = missing((project.value.name, "nome", .text), (project.value.summary, "resumo", .summary))
            return ("O projeto \(project.name) precisa de \(missing.names).", project.spot(.projects, missing.first))
        case ("projects", "url", "must start with https://"):
            let project = Entry(resume.projects, index)
            return (
                "O link do projeto \(project.name) precisa começar com https://.",
                project.spot(.projects, .url, in: .properties),
            )
        case ("experience", nil, "needs company and title"):
            let position = Entry(resume.experience, index)
            let missing = missing((position.value.company, "empresa", .text), (position.value.title, "cargo", .title))
            return (
                "A experiência \(position.name) precisa de \(missing.names).",
                position.spot(.experience, missing.first),
            )
        case ("experience", "bullets", let complaint):
            guard let number = match.4.flatMap({ Int($0) }) else { return nil }
            let position = Entry(resume.experience, index)
            let bullet = Entry(position.value.bullets, number)
            let subject = "Em \(position.name), o item \(bullet.number)"
            let spot = ResumeSpot(
                section: .experience, entry: position.id, field: bullet.id.map { ResumeField(.text, of: $0) },
            )
            switch complaint {
            case "is empty": return ("\(subject) está vazio.", spot)
            case "still has <placeholders>": return ("\(subject) \(placeholder).", spot)
            default: return nil
            }
        case ("awards", nil, "is empty"):
            let award = Entry(resume.awards, index)
            return ("O prêmio \(award.number) está vazio.", award.spot(.awards))
        case ("awards", nil, "still has <placeholders>"):
            let award = Entry(resume.awards, index)
            return ("O prêmio \(award.number) \(placeholder).", award.spot(.awards))
        case ("volunteering", nil, "needs role and organization"):
            let role = Entry(resume.volunteering, index)
            let missing = missing(
                (role.value.role, "função", .text), (role.value.organization, "organização", .organization),
            )
            return (
                "O voluntariado \(role.name) precisa de \(missing.names).", role.spot(.volunteering, missing.first),
            )
        case ("volunteering", nil, "still has <placeholders>"):
            let role = Entry(resume.volunteering, index)
            return (
                "O voluntariado \(role.number) \(placeholder).",
                role.spot(.volunteering, role.value.role.contains("<") ? .text : .organization),
            )
        default:
            return nil
        }
    }

    private typealias Part = (text: String, name: String, key: ResumeField.Key)

    private static func missing(_ first: Part, _ second: Part) -> (names: String, first: ResumeField.Key) {
        switch (first.text.isBlank, second.text.isBlank) {
        case (true, false): (first.name, first.key)
        case (false, true): (second.name, second.key)
        default: ("\(first.name) e \(second.name)", first.key)
        }
    }

    private struct Entry<Value: ItemValue> {
        let id: ItemID?
        let value: Value
        let number: Int

        init(_ list: [Item<Value>], _ index: Int) {
            let item = list.indices.contains(index) ? list[index] : nil
            id = item?.id
            value = item?.value ?? Value()
            number = index + 1
        }

        var name: String {
            value.text.isBlank ? "\(number)" : value.text
        }

        func spot(
            _ section: ResumeSection, _ key: ResumeField.Key = .text, in place: ResumeField.Place = .document,
        ) -> ResumeSpot {
            ResumeSpot(section: section, entry: id, field: id.map { ResumeField(key, of: $0, in: place) })
        }
    }
}
