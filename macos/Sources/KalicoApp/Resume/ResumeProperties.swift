import KalicoCore
import SwiftUI

struct ResumeProperties: View {
    let resume: ResumeModel
    let missing: [EngineStatus.MissingSkill]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                ChosenProperties(draft: ResumePart(resume), chosen: resume.chosen)
                    .id(resume.chosen)
                if !missing.isEmpty {
                    MissingSkills(skills: missing, add: resume.addSkill)
                }
            }
            .padding(EdgeInsets(top: 14, leading: 22, bottom: 24, trailing: 18))
        }
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(.line)
                .frame(width: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Propriedades")
    }
}

private struct ChosenProperties: View {
    let draft: ResumePart<Resume>
    let chosen: ItemID?

    var body: some View {
        if let chosen {
            if has(draft.skills, chosen) {
                SkillProperties(id: chosen, skill: draft.skills[item: chosen])
            } else if has(draft.experience, chosen) {
                ExperienceProperties(id: chosen, position: draft.experience[item: chosen])
            } else if has(draft.projects, chosen) {
                ProjectProperties(id: chosen, project: draft.projects[item: chosen])
            } else if has(draft.education, chosen) {
                EducationProperties(id: chosen, degree: draft.education[item: chosen])
            } else if has(draft.volunteering, chosen) {
                VolunteeringProperties(id: chosen, role: draft.volunteering[item: chosen])
            } else if has(draft.languages, chosen) {
                LanguageProperties(id: chosen, language: draft.languages[item: chosen])
            }
        } else {
            PersonalProperties(personal: draft.personal, position: draft.value.experience.first?.value)
        }
    }

    private func has(_ list: ResumePart<[Item<some ItemValue>]>, _ id: ItemID) -> Bool {
        list.value.contains { $0.id == id }
    }
}

private struct PersonalProperties: View {
    let personal: ResumePart<Resume.Personal>
    let position: Resume.Experience?

    var body: some View {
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
    let id: ItemID
    let skill: ResumePart<Resume.Skill>

    var body: some View {
        PropertyGroup(
            title: "Habilidade escolhida",
            help: "Outro nome é outra forma de dizer a mesma habilidade, como SPM para Swift Package Manager.",
        ) {
            PropertyField(title: "Nome", field: ResumeField(.text, of: id, in: .properties), text: skill.text)
            PropertyField(
                title: "Anos", field: ResumeField(.years, of: id, in: .properties), text: skill.years.yearsText,
                prompt: "opcional", accepts: { YearsText($0) != nil },
            )
            PropertyField(
                title: "Outros nomes", field: ResumeField(.aliases, of: id, in: .properties),
                text: skill.aliases.namesText, prompt: "opcional",
            )
        } actions: {
            if !skill.value.name.isEmpty {
                Button("Remover habilidade", systemImage: "minus.circle") { skill.resume.remove(id) }
                    .buttonStyle(.pill(.destructive, .small))
            }
        }
    }
}

private struct ExperienceProperties: View {
    let id: ItemID
    let position: ResumePart<Resume.Experience>

    var body: some View {
        PropertyGroup(title: "Experiência escolhida", help: PropertyHelp.dates) {
            PropertyField(title: "Empresa", field: ResumeField(.text, of: id, in: .properties), text: position.text)
            PropertyField(title: "Cargo", field: ResumeField(.title, of: id, in: .properties), text: position.title)
            PropertyField(
                title: "Local", field: ResumeField(.location, of: id, in: .properties), text: position.location.orEmpty,
            )
            PeriodFields(id: id, start: position.start.orEmpty, end: position.end.orEmpty)
        }
    }
}

private struct ProjectProperties: View {
    let id: ItemID
    let project: ResumePart<Resume.Project>

    var body: some View {
        PropertyGroup(title: "Projeto escolhido") {
            PropertyField(title: "Projeto", field: ResumeField(.text, of: id, in: .properties), text: project.text)
            PropertyField(
                title: "Sua função", field: ResumeField(.role, of: id, in: .properties), text: project.role.orEmpty,
            )
            PropertyField(title: "Link", field: ResumeField(.url, of: id, in: .properties), text: project.url.orEmpty)
            PropertyField(
                title: "Início", field: ResumeField(.start, of: id, in: .properties), text: project.start.orEmpty,
            )
            PropertyField(title: "Fim", field: ResumeField(.end, of: id, in: .properties), text: project.end.orEmpty)
            PropertyField(
                title: "Plataformas", field: ResumeField(.platforms, of: id, in: .properties),
                text: project.platforms.namesText,
            )
            PropertyField(
                title: "Habilidades", field: ResumeField(.skills, of: id, in: .properties),
                text: project.skills.namesText,
            )
        }
    }
}

private struct EducationProperties: View {
    let id: ItemID
    let degree: ResumePart<Resume.Education>

    var body: some View {
        PropertyGroup(title: "Formação escolhida", help: PropertyHelp.dates) {
            PropertyField(title: "Instituição", field: ResumeField(.text, of: id, in: .properties), text: degree.text)
            PropertyField(
                title: "Curso", field: ResumeField(.degree, of: id, in: .properties), text: degree.degree.orEmpty,
            )
            PeriodFields(id: id, start: degree.start.orEmpty, end: degree.end.orEmpty)
        }
    }
}

private struct VolunteeringProperties: View {
    let id: ItemID
    let role: ResumePart<Resume.Volunteer>

    var body: some View {
        PropertyGroup(title: "Voluntariado escolhido", help: PropertyHelp.dates) {
            PropertyField(title: "Função", field: ResumeField(.text, of: id, in: .properties), text: role.text)
            PropertyField(
                title: "Organização", field: ResumeField(.organization, of: id, in: .properties),
                text: role.organization,
            )
            PeriodFields(id: id, start: role.start.orEmpty, end: role.end.orEmpty)
        }
    }
}

private struct LanguageProperties: View {
    let id: ItemID
    let language: ResumePart<Resume.Language>

    var body: some View {
        PropertyGroup(title: "Idioma escolhido") {
            PropertyField(title: "Idioma", field: ResumeField(.text, of: id, in: .properties), text: language.text)
            PropertyField(
                title: "Nível", field: ResumeField(.level, of: id, in: .properties), text: language.level.orEmpty,
            )
        }
    }
}

private struct PeriodFields: View {
    let id: ItemID
    let start: ResumePart<String>
    let end: ResumePart<String>

    var body: some View {
        PropertyField(title: "Início", field: ResumeField(.start, of: id, in: .properties), text: start)
        PropertyField(
            title: "Fim", field: ResumeField(.end, of: id, in: .properties), text: end, prompt: "present",
        )
    }
}

private struct PropertyGroup<Fields: View, Actions: View>: View {
    var title: String?
    var help: String?
    @ViewBuilder let fields: Fields
    @ViewBuilder let actions: Actions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                PropertyTitle(text: title)
            }
            VStack(alignment: .leading, spacing: 0) { fields }
            if let help {
                PropertyHelp(text: help)
            }
            actions
        }
    }
}

extension PropertyGroup where Actions == EmptyView {
    init(title: String? = nil, help: String? = nil, @ViewBuilder fields: () -> Fields) {
        self.init(title: title, help: help, fields: fields) { EmptyView() }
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
                        Text(skill.name)
                            .lettering(.name)
                            .foregroundStyle(.title)
                        Text(skill.jobsText)
                            .lettering(.support)
                            .monospacedDigit()
                            .foregroundStyle(.textMuted)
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
