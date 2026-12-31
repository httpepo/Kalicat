import KalicoCore
import SwiftUI

struct PersonalHeader: View, @MainActor Equatable {
    let personal: ResumePart<Resume.Personal>
    let position: Resume.Experience?

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            DocumentText(
                title: "Nome completo", field: ResumeField(.fullName), text: personal.fullName, lettering: .phrase,
                ink: .title,
            )
            .padding(.bottom, 1)
            DocumentText(
                title: "Título profissional", field: ResumeField(.headline), text: personal.headline.orEmpty,
                prompt: personal.value.currentTitle ?? position?.title, lettering: .reading,
            )
            .help("Opcional. Sem ele, vale o cargo atual.")
            FlowLayout(spacing: 22, lineSpacing: 6) {
                contact("E-mail", .email, personal.email.orEmpty)
                contact("Telefone", .phone, personal.phone.orEmpty)
                contact("Local", .location, personal.location.orEmpty)
                    .help("Como aparece no currículo.")
                contact("LinkedIn", .linkedin, personal.links.linkedin.linkText)
            }
        }
    }

    private func contact(_ title: String, _ key: ResumeField.Key, _ text: ResumePart<String>) -> some View {
        DocumentText(title: title, field: ResumeField(key), text: text, ink: .textSecondary)
    }
}

struct SummarySection: View, @MainActor Equatable {
    let summary: ResumePart<String?>
    let titles: ResumePart<[Item<Resume.Line>]>

    var body: some View {
        DocumentSection(section: .summary) {
            DocumentText(
                title: "Resumo", field: ResumeField(.summary), text: summary.orEmpty, lettering: .reading,
                fillsWidth: true, hasLines: true,
            )
            .help("Duas linhas bastam. O Kalicat pode adaptar o texto a cada vaga, só com fatos deste currículo.")
            VStack(alignment: .leading, spacing: 7) {
                Text("Títulos que podem aparecer no topo, conforme a vaga")
                    .lettering(.support)
                    .foregroundStyle(.textMuted)
                    .help("O primeiro é o padrão.")
                ItemList(
                    list: titles, layout: FlowLayout(spacing: 6, lineSpacing: 6), arrangement: .line,
                ) { part in
                    TextChip(part: part, title: "Título", new: "título")
                }
            }
        }
    }
}

struct SkillsSection: View, @MainActor Equatable {
    let skills: ResumePart<[Item<Resume.Skill>]>

    var body: some View {
        DocumentSection(section: .skills) {
            ItemList(
                list: skills, layout: FlowLayout(spacing: 7, lineSpacing: 7), arrangement: .line,
            ) { part in
                SkillChip(part: part)
            }
        }
    }
}

struct ExperienceSection: View, @MainActor Equatable {
    let positions: ResumePart<[Item<Resume.Experience>]>

    var body: some View {
        DocumentSection(section: .experience, help: "Da mais recente para a mais antiga.") {
            ItemList(list: positions, layout: RowLayout(spacing: 6)) { part in
                EntryBlock(part: part, new: "experiência", padding: 14) {
                    let position = part.value
                    EntryHeader(
                        part: part, name: "Empresa", detail: "Cargo", key: .title, detailText: position.title,
                        lettering: .reading, height: 26,
                    ) {
                        PeriodButton(
                            part: part, period: Resume.period(from: position.value.start, to: position.value.end),
                        )
                    }
                    ItemList(
                        list: position.bullets, layout: RowLayout(spacing: 9), isInChosenEntry: part.isChosen,
                        hasSpare: part.isChosen,
                    ) { bullet in
                        BulletRow(part: bullet)
                    }
                    .padding(.top, 10)
                }
            }
        }
    }
}

struct ProjectsSection: View, @MainActor Equatable {
    let projects: ResumePart<[Item<Resume.Project>]>

    var body: some View {
        DocumentSection(section: .projects, note: "Cada currículo mostra os projetos mais próximos da vaga.") {
            EntryList(list: projects) { part in
                EntryBlock(part: part, new: "projeto", padding: 5) {
                    EntryHeader(
                        part: part, name: "Projeto", detail: "Sua função", key: .role,
                        detailText: part.value.role.orEmpty,
                    )
                    DocumentText(
                        title: "Resumo do projeto", field: ResumeField(.summary, of: part.id),
                        text: part.value.summary, ink: .textSecondary, fillsWidth: true,
                    )
                    .padding(.top, 2)
                }
            }
        }
    }
}

struct EducationSection: View, @MainActor Equatable {
    let degrees: ResumePart<[Item<Resume.Education>]>

    var body: some View {
        DocumentSection(section: .education) {
            EntryList(list: degrees) { part in
                let degree = part.value
                EntryBlock(part: part, new: "formação", padding: 5) {
                    EntryHeader(
                        part: part, name: "Instituição", detail: "Curso", key: .degree,
                        detailText: degree.degree.orEmpty,
                    )
                    PeriodLine(part: part, period: Resume.period(from: degree.value.start, to: degree.value.end))
                }
            }
        }
    }
}

struct VolunteeringSection: View, @MainActor Equatable {
    let roles: ResumePart<[Item<Resume.Volunteer>]>

    var body: some View {
        DocumentSection(section: .volunteering) {
            EntryList(list: roles) { part in
                let role = part.value
                EntryBlock(part: part, new: "voluntariado", padding: 5) {
                    EntryHeader(
                        part: part, name: "Função", detail: "Organização", key: .organization,
                        detailText: role.organization,
                    )
                    PeriodLine(part: part, period: Resume.period(from: role.value.start, to: role.value.end))
                }
            }
        }
    }
}

struct LanguagesSection: View, @MainActor Equatable {
    let languages: ResumePart<[Item<Resume.Language>]>

    var body: some View {
        DocumentSection(section: .languages) {
            EntryList(list: languages) { part in
                EntryBlock(part: part, new: "idioma", padding: 5) {
                    EntryHeader(
                        part: part, name: "Idioma", detail: "Nível", key: .level, detailText: part.value.level.orEmpty,
                    )
                }
            }
        }
    }
}

struct LinesSection: View, @MainActor Equatable {
    let section: ResumeSection
    let title: String
    let new: String
    let lines: ResumePart<[Item<Resume.Line>]>

    var body: some View {
        DocumentSection(section: section) {
            ItemList(list: lines, layout: RowLayout(spacing: 4)) { part in
                LineRow(part: part, title: title, new: new)
            }
        }
    }
}

private struct EntryList<Value: ItemValue, Row: View>: View {
    let list: ResumePart<[Item<Value>]>
    @ViewBuilder let row: (ItemPart<Value>) -> Row

    var body: some View {
        ItemList(list: list, layout: RowLayout(), row: row)
            .padding(.vertical, -5)
    }
}

private struct DocumentSection<Content: View>: View {
    let section: ResumeSection
    var help = ""
    var note: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(section.title)
                .lettering(.name)
                .foregroundStyle(.textMuted)
                .help(help)
                .accessibilityAddTraits(.isHeader)
            content
            if let note {
                Text(note)
                    .lettering(.support)
                    .foregroundStyle(.textMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .geometryGroup()
    }
}
