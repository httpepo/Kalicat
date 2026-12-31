import KalicoCore
import SwiftUI

struct ResumeDocument: View {
    private static let widest: CGFloat = 660

    let resume: ResumeModel
    let margin: CGFloat
    @State private var position = ScrollPosition(idType: Never.self)
    @State private var places = DocumentPlaces()
    @Environment(\.isStill) private var isStill

    var body: some View {
        let draft = ResumePart(resume)
        ScrollView {
            RowLayout(spacing: 34) {
                PersonalHeader(personal: draft.personal, position: draft.value.experience.first?.value)
                    .hasPlace(.section(.personal))
                SummarySection(summary: draft.summary, titles: draft.titles)
                    .hasPlace(.section(.summary))
                SkillsSection(skills: draft.skills)
                    .hasPlace(.section(.skills))
                ExperienceSection(positions: draft.experience)
                    .hasPlace(.section(.experience))
                ProjectsSection(projects: draft.projects)
                    .hasPlace(.section(.projects))
                EducationSection(degrees: draft.education)
                    .hasPlace(.section(.education))
                LinesSection(section: .awards, title: "Prêmio", new: "prêmio", lines: draft.awards)
                    .hasPlace(.section(.awards))
                VolunteeringSection(roles: draft.volunteering)
                    .hasPlace(.section(.volunteering))
                LanguagesSection(languages: draft.languages)
                    .hasPlace(.section(.languages))
                LinesSection(
                    section: .certifications, title: "Certificação", new: "certificação", lines: draft.certifications,
                )
                .hasPlace(.section(.certifications))
            }
            .frame(maxWidth: Self.widest)
            .padding(EdgeInsets(top: 10, leading: margin, bottom: 60, trailing: margin))
            .frame(maxWidth: .infinity)
            .coordinateSpace(.document)
        }
        .scrollPosition($position)
        .environment(\.documentPlaces, places)
        .onScrollGeometryChange(for: ResumeScroll.self) { space in
            ResumeScroll(
                offset: space.contentOffset.y, viewport: space.containerSize.height, content: space.contentSize.height,
            )
        } action: { old, new in
            places.follow(new)
            guard new.offset != old.offset else { return }
            resume.offset = new.offset
            if places.mark.follows(new.offset) {
                resume.section = places.sectionInView
            }
        }
        .onScrollPhaseChange { _, phase in
            if phase == .idle {
                places.mark.rest(at: places.scroll.offset)
            }
        }
        .onAppear {
            places.keepsInPlace = { position.scrollTo(y: $0) }
            if resume.sought == nil {
                position.scrollTo(y: resume.offset)
            }
        }
        .onChange(of: resume.focus) {
            if let focus = resume.focus {
                places.hold(focus.place == .document ? .field(focus) : focus.item.map { .item($0) } ?? .field(focus))
            }
        }
        .onChange(of: resume.sought, initial: true) {
            guard let target = resume.sought else { return }
            resume.sought = nil
            Task { lead(to: target) }
        }
        .background { CurrentItemCommands(resume: resume) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Documento do currículo")
    }

    private func lead(to target: ResumeTarget) {
        guard let offset = places.offset(showing: target), offset != places.scroll.offset else { return }
        places.mark.head(to: offset)
        withAnimation(isStill ? nil : .smooth(duration: 0.35)) { position.scrollTo(y: offset) }
    }
}
