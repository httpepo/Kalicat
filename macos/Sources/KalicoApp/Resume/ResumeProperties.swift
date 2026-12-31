import KalicoCore
import SwiftUI

struct ResumeProperties: View {
    private static let margins = EdgeInsets(top: 14, leading: 22, bottom: 24, trailing: 18)

    let resume: ResumeModel
    let missing: [EngineStatus.MissingSkill]
    let width: CGFloat
    @Environment(\.textScale) private var scale

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ChosenProperties(draft: ResumePart(resume), chosen: resume.chosen)
                    .id(resume.chosen)
                if !missing.isEmpty {
                    MissingSkills(skills: missing, add: resume.addSkill)
                }
            }
            .padding(Self.margins)
        }
        .environment(\.propertyTitlesAreAbove, !hasRoomForTitles)
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(.line)
                .frame(width: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Propriedades")
    }
}

extension ResumeProperties {
    private var hasRoomForTitles: Bool {
        let room = width - Self.margins.leading - Self.margins.trailing
        return room - PropertyField.titleWidth(at: scale) - PropertyField.spacing >= PropertyField.leastWidth * scale
    }
}

private struct ChosenProperties: View {
    let draft: ResumePart<Resume>
    let chosen: ItemID?

    var body: some View {
        if let skill = chosen(in: draft.skills) {
            SkillProperties(chosen: skill)
        } else if let position = chosen(in: draft.experience) {
            ExperienceProperties(chosen: position)
        } else if let project = chosen(in: draft.projects) {
            ProjectProperties(chosen: project)
        } else if let degree = chosen(in: draft.education) {
            EducationProperties(chosen: degree)
        } else if let role = chosen(in: draft.volunteering) {
            VolunteeringProperties(chosen: role)
        } else if let language = chosen(in: draft.languages) {
            LanguageProperties(chosen: language)
        } else {
            PersonalProperties(personal: draft.personal, position: draft.value.experience.first?.value)
        }
    }

    private func chosen<Value: ItemValue>(in list: ResumePart<[Item<Value>]>) -> Chosen<Value>? {
        list.value.first { $0.id == chosen }.map { item in
            Chosen(id: item.id, value: list[item: item.id], isSpare: list.resume.isSpare(item))
        }
    }
}

private struct Chosen<Value: ItemValue> {
    let id: ItemID
    let value: ResumePart<Value>
    let isSpare: Bool

    @MainActor
    func field(
        _ title: String, _ key: ResumeField.Key, _ text: ResumePart<String>, prompt: String = "",
        accepts: @escaping (String) -> Bool = { _ in true },
    ) -> PropertyField {
        PropertyField(
            title: title, field: ResumeField(key, of: id, in: .properties), text: text, prompt: prompt,
            accepts: accepts,
        )
    }
}

private struct PersonalProperties: View {
    let personal: ResumePart<Resume.Personal>
    let position: Resume.Experience?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PropertyGroup(title: "Dados pessoais") {
                property("Nome", .firstName, personal.firstName.orEmpty)
                property("Sobrenome", .lastName, personal.lastName.orEmpty)
                property(
                    "Nome completo", .fullName, personal.name.orEmpty, prompt: names,
                    help: "Opcional. Sem ele, vale nome e sobrenome.",
                )
            }
            PropertyGroup {
                property("Cidade", .city, personal.city.orEmpty)
                property("Estado", .region, personal.region.orEmpty)
                property("País", .country, personal.country.orEmpty)
            }
            PropertyGroup {
                property("GitHub", .github, personal.links.github.linkText)
                property("Portfólio", .portfolio, personal.links.portfolio.linkText)
                property("Site", .website, personal.links.website.linkText, help: "Aparece quando não há portfólio.")
            }
            PropertyGroup {
                property(
                    "Anos de experiência", .years, personal.yearsOfExperience.years.yearsText,
                    help: "Opcional, em anos inteiros. Responde aos formulários que perguntam.",
                    accepts: { YearsText($0, isWhole: true) != nil },
                )
                property(
                    "Empresa atual", .currentCompany, personal.currentCompany.orEmpty, prompt: position?.company,
                    help: "Opcional. Sem ela, vale a primeira experiência.",
                )
                property(
                    "Cargo atual", .currentTitle, personal.currentTitle.orEmpty, prompt: position?.title,
                    help: "Opcional. Sem ele, vale o da primeira experiência.",
                )
            }
        }
    }

    private var names: String {
        [personal.value.firstName, personal.value.lastName].compactMap(\.self).joined(separator: " ")
    }

    @ViewBuilder
    private func property(
        _ title: String, _ key: ResumeField.Key, _ text: ResumePart<String>, prompt: String? = nil, help: String? = nil,
        accepts: @escaping (String) -> Bool = { _ in true },
    ) -> some View {
        PropertyField(
            title: title, field: ResumeField(key, in: .properties), text: text, prompt: prompt ?? "", accepts: accepts,
        )
        if let help {
            PropertyHelp(text: help)
                .padding(.bottom, 8)
        }
    }
}

private struct SkillProperties: View {
    let chosen: Chosen<Resume.Skill>

    var body: some View {
        let skill = chosen.value
        VStack(alignment: .leading, spacing: 10) {
            PropertyGroup(
                title: "Habilidade escolhida",
                help: "Outro nome é outra forma de dizer a mesma habilidade, como SPM para Swift Package Manager.",
            ) {
                chosen.field("Nome", .text, skill.text)
                chosen.field("Anos", .years, skill.years.yearsText, prompt: "opcional") { YearsText($0) != nil }
                chosen.field("Outros nomes", .aliases, skill.aliases.namesText, prompt: "opcional")
            }
            if !chosen.isSpare {
                Button("Remover habilidade", systemImage: "minus.circle") { skill.resume.remove(chosen.id) }
                    .buttonStyle(.pill(.destructive, .small))
            }
        }
    }
}

private struct ExperienceProperties: View {
    let chosen: Chosen<Resume.Experience>

    var body: some View {
        let position = chosen.value
        PropertyGroup(title: "Experiência escolhida", help: PropertyHelp.dates, remove: chosen.removal("experiência")) {
            chosen.field("Empresa", .text, position.text)
            chosen.field("Cargo", .title, position.title)
            chosen.field("Local", .location, position.location.orEmpty)
            chosen.field("Início", .start, position.start.orEmpty)
            chosen.field("Fim", .end, position.end.orEmpty, prompt: "present")
        }
    }
}

private struct ProjectProperties: View {
    let chosen: Chosen<Resume.Project>

    var body: some View {
        let project = chosen.value
        PropertyGroup(title: "Projeto escolhido", remove: chosen.removal("projeto")) {
            chosen.field("Projeto", .text, project.text)
            chosen.field("Sua função", .role, project.role.orEmpty)
            chosen.field("Link", .url, project.url.orEmpty)
            chosen.field("Início", .start, project.start.orEmpty)
            chosen.field("Fim", .end, project.end.orEmpty)
            chosen.field("Plataformas", .platforms, project.platforms.namesText)
            chosen.field("Habilidades", .skills, project.skills.namesText)
        }
    }
}

private struct EducationProperties: View {
    let chosen: Chosen<Resume.Education>

    var body: some View {
        let degree = chosen.value
        PropertyGroup(title: "Formação escolhida", help: PropertyHelp.dates, remove: chosen.removal("formação")) {
            chosen.field("Instituição", .text, degree.text)
            chosen.field("Curso", .degree, degree.degree.orEmpty)
            chosen.field("Início", .start, degree.start.orEmpty)
            chosen.field("Fim", .end, degree.end.orEmpty, prompt: "present")
        }
    }
}

private struct VolunteeringProperties: View {
    let chosen: Chosen<Resume.Volunteer>

    var body: some View {
        let role = chosen.value
        PropertyGroup(
            title: "Voluntariado escolhido", help: PropertyHelp.dates, remove: chosen.removal("voluntariado"),
        ) {
            chosen.field("Função", .text, role.text)
            chosen.field("Organização", .organization, role.organization)
            chosen.field("Início", .start, role.start.orEmpty)
            chosen.field("Fim", .end, role.end.orEmpty, prompt: "present")
        }
    }
}

private struct LanguageProperties: View {
    let chosen: Chosen<Resume.Language>

    var body: some View {
        let language = chosen.value
        PropertyGroup(title: "Idioma escolhido", remove: chosen.removal("idioma")) {
            chosen.field("Idioma", .text, language.text)
            chosen.field("Nível", .level, language.level.orEmpty)
        }
    }
}

private struct Removal {
    let title: String
    let act: () -> Void
}

extension Chosen {
    @MainActor
    fileprivate func removal(_ what: String) -> Removal? {
        isSpare ? nil : Removal(title: "Remover \(what)") { value.resume.remove(id) }
    }
}

private struct PropertyGroup<Fields: View>: View {
    var title: String?
    var help: String?
    var remove: Removal?
    @ViewBuilder let fields: Fields

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                HStack(spacing: 8) {
                    PropertyTitle(text: title)
                    Spacer(minLength: 0)
                    if let remove {
                        Button(remove.title, systemImage: "minus.circle", action: remove.act)
                            .symbolSize(14, .regular)
                            .buttonStyle(.icon)
                            .padding(.vertical, -3)
                            .help("\(remove.title) (⌃⌘⌫)")
                    }
                }
            }
            VStack(alignment: .leading, spacing: 0) { fields }
            if let help {
                PropertyHelp(text: help)
            }
        }
    }
}

private struct PropertyTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .lettering(.name)
            .foregroundStyle(.title)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct PropertyHelp: View {
    static let dates = "As datas aparecem como você escrever. Sem o fim, o currículo mostra “present”."

    let text: String

    var body: some View {
        Text(text)
            .lettering(.support)
            .foregroundStyle(.textMuted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct MissingSkills: View {
    let skills: [EngineStatus.MissingSkill]
    let add: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 5) {
                PropertyTitle(text: "Vagas pediram e você não tem")
                Text("Se você sabe, adicione. Essas vagas voltam para avaliação.")
                    .lettering(.body)
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 8) {
                ForEach(skills, id: \.name) { skill in
                    HStack(spacing: 10) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 10) { MissingSkillText(skill: skill) }
                            VStack(alignment: .leading, spacing: 0) { MissingSkillText(skill: skill) }
                        }
                        Spacer(minLength: 0)
                        Button("Adicionar") { add(skill.name) }
                            .buttonStyle(.pill(.secondary, .small))
                            .accessibilityLabel("Adicionar \(skill.name)")
                    }
                }
            }
        }
        .padding(.top, 25)
        .overlay(alignment: .top) { Rule() }
    }
}

private struct MissingSkillText: View {
    let skill: EngineStatus.MissingSkill

    var body: some View {
        Text(skill.name)
            .lettering(.name)
            .foregroundStyle(.title)
        Text(skill.jobsText)
            .lettering(.support)
            .monospacedDigit()
            .foregroundStyle(.textMuted)
            .fixedSize()
    }
}
