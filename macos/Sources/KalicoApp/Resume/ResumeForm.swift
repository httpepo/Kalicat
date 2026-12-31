import KalicoCore
import SwiftUI

struct ResumeForm: View {
    let resume: ResumeModel

    var body: some View {
        let draft = ResumePart(resume)
        ScrollViewReader { proxy in
            Form {
                switch resume.section {
                case .personal: PersonalForm(personal: draft.personal, position: draft.value.experience.first?.value)
                case .summary: SummaryForm(draft: draft)
                case .skills: SkillsForm(skills: draft.skills)
                case .experience: ExperienceForm(positions: draft.experience)
                case .projects: ProjectsForm(projects: draft.projects)
                case .education: EducationForm(degrees: draft.education)
                case .awards: AwardsForm(awards: draft.awards)
                case .volunteering: VolunteeringForm(roles: draft.volunteering)
                case .languages: LanguagesForm(languages: draft.languages)
                case .certifications: CertificationsForm(certifications: draft.certifications)
                }
            }
            .id(resume.section)
            .formStyle(.grouped)
            .autocorrectionDisabled()
            .background { FocusedItemCommands(resume: resume) }
            .onChange(of: resume.focus) {
                if let focus = resume.focus {
                    proxy.scrollTo(focus)
                }
            }
        }
    }
}

private struct PersonalForm: View {
    let personal: ResumePart<Resume.Personal>
    let position: Resume.Experience?

    var body: some View {
        Section("Nome") {
            ResumeTextField("Nome", ResumeField(.firstName), personal.firstName.orEmpty)
            ResumeTextField("Sobrenome", ResumeField(.lastName), personal.lastName.orEmpty)
            ResumeTextField(
                "Nome completo", ResumeField(.fullName), personal.name.orEmpty,
                prompt: [personal.value.firstName, personal.value.lastName].compactMap(\.self).joined(separator: " "),
                help: "Opcional. Sem ele, vale nome e sobrenome.",
            )
        }
        Section("Contato") {
            ResumeTextField("E-mail", ResumeField(.email), personal.email.orEmpty)
            ResumeTextField("Telefone", ResumeField(.phone), personal.phone.orEmpty)
        }
        Section("Onde você mora") {
            ResumeTextField(
                "Local", ResumeField(.location), personal.location.orEmpty, help: "Como aparece no currículo.",
            )
            ResumeTextField("Cidade", ResumeField(.city), personal.city.orEmpty)
            ResumeTextField("Estado", ResumeField(.region), personal.region.orEmpty)
            ResumeTextField("País", ResumeField(.country), personal.country.orEmpty)
        }
        Section("Links") {
            ResumeTextField("LinkedIn", ResumeField(.linkedin), personal.links.linkedin.orEmpty)
            ResumeTextField("GitHub", ResumeField(.github), personal.links.github.orEmpty)
            ResumeTextField("Portfólio", ResumeField(.portfolio), personal.links.portfolio.orEmpty)
            ResumeTextField(
                "Site", ResumeField(.website), personal.links.website.orEmpty, help: "Aparece quando não há portfólio.",
            )
        }
        Section("Trabalho") {
            ResumeTextField(
                "Título profissional", ResumeField(.headline), personal.headline.orEmpty,
                prompt: personal.value.currentTitle ?? position?.title, help: "Opcional. Sem ele, vale o cargo atual.",
            )
            ResumeYearsField(
                "Anos de experiência", ResumeField(.years), personal.yearsOfExperience.years,
                help: "Opcional, em anos inteiros. Responde aos formulários que perguntam.",
            )
            ResumeTextField(
                "Empresa atual", ResumeField(.currentCompany), personal.currentCompany.orEmpty,
                prompt: position?.company, help: "Opcional. Sem ela, vale a primeira experiência.",
            )
            ResumeTextField(
                "Cargo atual", ResumeField(.currentTitle), personal.currentTitle.orEmpty,
                prompt: position?.title, help: "Opcional. Sem ele, vale o da primeira experiência.",
            )
        }
    }
}

private struct SummaryForm: View {
    let draft: ResumePart<Resume>

    var body: some View {
        Section {
            ResumeProse("Resumo", ResumeField(.summary), draft.summary.orEmpty)
        } header: {
            Text("Resumo")
        } footer: {
            Text("Duas linhas bastam. O Kalicat pode adaptar o texto a cada vaga, só com fatos deste currículo.")
        }
        Section {
            ItemRows(words: ItemWords(title: "Título", new: "Adicionar título"), list: draft.titles)
        } header: {
            Text("Títulos")
        } footer: {
            Text("Variações do seu cargo que o currículo pode mostrar no topo, conforme a vaga. A primeira é a padrão.")
        }
    }
}

private struct SkillsForm: View {
    let skills: ResumePart<[Item<Resume.Skill>]>

    var body: some View {
        Section {
            ItemRows(words: ItemWords(title: "Habilidade", new: "Adicionar habilidade"), list: skills) { id, skill in
                CompactYearsField(ResumeField(.years, of: id), skill.years)
            } detail: { _, skill in
                ItemTokens(words: ItemWords(title: "Outro nome", new: "outro nome"), list: skill.aliases)
            }
        } footer: {
            Text(
                "Outro nome é outra forma de dizer a mesma habilidade, como SPM para Swift Package Manager. "
                    + "Os anos são opcionais.",
            )
        }
    }
}

private struct ExperienceForm: View {
    let positions: ResumePart<[Item<Resume.Experience>]>

    var body: some View {
        let open = positions.resume.entry(in: positions.value)
        Section {
            ItemRows(
                words: ItemWords(title: "Empresa", new: "Adicionar experiência"), list: positions, open: open,
            ) { id, position in
                EntrySummary(entry: id, text: position.value.title, name: position.value.company)
            } detail: { _, _ in }
        } footer: {
            Text("Da mais recente para a mais antiga.")
        }
        if let open {
            let position = positions[item: open]
            Section {
                ResumeTextField("Cargo", ResumeField(.title, of: open), position.title)
                ResumeTextField("Local", ResumeField(.location, of: open), position.location.orEmpty)
                ResumeTextField("Início", ResumeField(.start, of: open), position.start.orEmpty)
                ResumeTextField("Fim", ResumeField(.end, of: open), position.end.orEmpty)
            } header: {
                Text(position.value.company)
            } footer: {
                DatesHelp()
            }
            Section {
                ItemRows(
                    words: ItemWords(title: "Item", new: "Adicionar item"), list: position.bullets,
                    accessory: { _, _ in },
                ) { _, bullet in
                    ItemTokens(words: ItemWords(title: "Habilidade", new: "habilidade"), list: bullet.skills)
                }
            } header: {
                Text("O que você fez")
            } footer: {
                Text("As habilidades ajudam o Kalicat a escolher os itens que combinam com cada vaga.")
            }
        }
    }
}

private struct ProjectsForm: View {
    let projects: ResumePart<[Item<Resume.Project>]>

    var body: some View {
        let open = projects.resume.entry(in: projects.value)
        Section {
            ItemRows(
                words: ItemWords(title: "Projeto", new: "Adicionar projeto"), list: projects, open: open,
            ) { id, project in
                EntrySummary(entry: id, text: project.value.role ?? "", name: project.value.name)
            } detail: { _, _ in }
        } footer: {
            Text("Cada currículo mostra os projetos mais próximos da vaga.")
        }
        if let open {
            let project = projects[item: open]
            Section(project.value.name) {
                ResumeTextField("Sua função", ResumeField(.role, of: open), project.role.orEmpty)
                ResumeTextField("Link", ResumeField(.url, of: open), project.url.orEmpty)
                ResumeTextField("Início", ResumeField(.start, of: open), project.start.orEmpty)
                ResumeTextField("Fim", ResumeField(.end, of: open), project.end.orEmpty)
                LabeledContent("Plataformas") {
                    ItemTokens(words: ItemWords(title: "Plataforma", new: "plataforma"), list: project.platforms)
                }
                LabeledContent("Habilidades") {
                    ItemTokens(words: ItemWords(title: "Habilidade", new: "habilidade"), list: project.skills)
                }
            }
            Section("Resumo do projeto") {
                ResumeProse("Resumo do projeto", ResumeField(.summary, of: open), project.summary)
            }
        }
    }
}

private struct EducationForm: View {
    let degrees: ResumePart<[Item<Resume.Education>]>

    var body: some View {
        let open = degrees.resume.entry(in: degrees.value)
        Section {
            ItemRows(
                words: ItemWords(title: "Instituição", new: "Adicionar formação"), list: degrees, open: open,
            ) { id, degree in
                EntrySummary(entry: id, text: degree.value.degree ?? "", name: degree.value.institution)
            } detail: { _, _ in }
        }
        if let open {
            let degree = degrees[item: open]
            Section {
                ResumeTextField("Curso", ResumeField(.degree, of: open), degree.degree.orEmpty)
                ResumeTextField("Início", ResumeField(.start, of: open), degree.start.orEmpty)
                ResumeTextField("Fim", ResumeField(.end, of: open), degree.end.orEmpty)
            } header: {
                Text(degree.value.institution)
            } footer: {
                DatesHelp()
            }
        }
    }
}

private struct AwardsForm: View {
    let awards: ResumePart<[Item<Resume.Line>]>

    var body: some View {
        Section {
            ItemRows(words: ItemWords(title: "Prêmio", new: "Adicionar prêmio"), list: awards)
        } footer: {
            Text("Um por linha, como deve aparecer no currículo.")
        }
    }
}

private struct VolunteeringForm: View {
    let roles: ResumePart<[Item<Resume.Volunteer>]>

    var body: some View {
        let open = roles.resume.entry(in: roles.value)
        Section {
            ItemRows(
                words: ItemWords(title: "Função", new: "Adicionar voluntariado"), list: roles, open: open,
            ) { id, role in
                EntrySummary(entry: id, text: role.value.organization, name: role.value.role)
            } detail: { _, _ in }
        }
        if let open {
            let role = roles[item: open]
            Section {
                ResumeTextField("Organização", ResumeField(.organization, of: open), role.organization)
                ResumeTextField("Início", ResumeField(.start, of: open), role.start.orEmpty)
                ResumeTextField("Fim", ResumeField(.end, of: open), role.end.orEmpty)
            } header: {
                Text(role.value.role)
            } footer: {
                DatesHelp()
            }
        }
    }
}

private struct LanguagesForm: View {
    let languages: ResumePart<[Item<Resume.Language>]>

    var body: some View {
        Section {
            ItemRows(words: ItemWords(title: "Idioma", new: "Adicionar idioma"), list: languages) { id, language in
                CompactField("Nível", ResumeField(.level, of: id), language.level.orEmpty)
            } detail: { _, _ in }
        }
    }
}

private struct CertificationsForm: View {
    let certifications: ResumePart<[Item<Resume.Line>]>

    var body: some View {
        Section {
            ItemRows(words: ItemWords(title: "Certificação", new: "Adicionar certificação"), list: certifications)
        }
    }
}

private struct DatesHelp: View {
    var body: some View {
        Text("As datas aparecem como você escrever. Sem o fim, o currículo mostra “present”.")
    }
}

private struct EntrySummary: View {
    let entry: ItemID
    let text: String
    let name: String
    @Environment(ResumeModel.self) private var resume

    var body: some View {
        if !text.isEmpty {
            Button(text) { resume.open(entry) }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .accessibilityLabel("Abrir \(name), \(text)")
        }
    }
}
