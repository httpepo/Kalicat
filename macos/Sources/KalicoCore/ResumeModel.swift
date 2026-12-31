import Foundation
import Observation
import os

@MainActor
@Observable
public final class ResumeModel {
    public enum Disk: Equatable, Sendable {
        case asLoaded
        case changed
        case unreadable(EngineError)
    }

    public enum Refusal: Equatable, Sendable {
        case invalid([ResumeProblem])
        case failed(EngineError)
    }

    public enum Notice: Equatable, Sendable {
        case saved
        case removed(ItemID, name: String, before: Resume)
    }

    private struct File {
        let version: String
        let resume: Resume
        let blanks: Set<ItemID>
        let problems: [ResumeProblem]
        private let content: Data?

        init(version: String, resume: Resume, blanks: Set<ItemID>, problems: [ResumeProblem]) {
            self.version = version
            self.resume = resume
            self.blanks = blanks
            self.problems = problems
            content = Self.content(of: resume, besides: blanks)
        }

        func isSame(as resume: Resume) -> Bool {
            content == Self.content(of: resume, besides: blanks)
        }

        private static func content(of resume: Resume, besides blanks: Set<ItemID>) -> Data? {
            try? EngineJSON.encode(resume.withoutBlankItems(except: blanks))
        }
    }

    private nonisolated static let log = Logger(subsystem: "com.jobengine.kalico", category: "engine")

    public var section = ResumeSection.personal
    public var sought: ResumeTarget?
    public var isAskingToReload = false
    public private(set) var chosen: ItemID?
    public private(set) var hasChanges = false
    public private(set) var isSaving = false
    public private(set) var disk = Disk.asLoaded
    public private(set) var refusal: Refusal?
    public private(set) var notice: Notice?
    private var file: File?
    private var edited = Resume()

    @ObservationIgnored public var offset: CGFloat = 0
    @ObservationIgnored private let engine: EngineClient
    @ObservationIgnored private let home: KalicoHome
    @ObservationIgnored private let work = SerialRefresh()
    @ObservationIgnored private var isSaveDue = false

    public init(engine: EngineClient, home: KalicoHome) {
        self.engine = engine
        self.home = home
    }

    public var isLoaded: Bool {
        file != nil
    }

    public var problems: [ResumeProblem] {
        if case let .invalid(problems) = refusal {
            return problems
        }
        return file?.problems ?? []
    }

    public var problemCount: Int {
        if case .unreadable = disk {
            return problems.count + 1
        }
        return problems.count
    }

    public var draft: Resume {
        get { edited }
        set {
            guard newValue != edited else { return }
            edited = newValue
            notice = nil
            tidy()
            compareWithFile()
        }
    }

    public var focus: ResumeField? {
        didSet {
            if focus != oldValue {
                tidy()
                followFocus()
            }
        }
    }

    public func refresh() async {
        await work.run(synchronize)
    }

    public func followFile() async {
        let changes = home.resumeChanges()
        await refresh()
        for await _ in changes {
            await refresh()
        }
    }

    public func save() async {
        isSaveDue = true
        await refresh()
    }

    public func discardChanges() {
        guard let file else { return }
        edited = file.resume
        tidy()
        hasChanges = false
        refusal = nil
        notice = nil
    }

    public func reload() async {
        discardChanges()
        await refresh()
    }

    public func show(_ section: ResumeSection) {
        if section == .skills, let spare = edited.skills.last {
            fillIn(spare.id)
        } else {
            go(to: section)
        }
    }

    public func show(_ spot: ResumeSpot) {
        if let field = spot.field {
            focus = field
            seek(field)
        } else if let entry = spot.entry {
            choose(entry)
            sought = .item(entry)
        } else {
            show(spot.section)
        }
    }

    public func go(to section: ResumeSection) {
        self.section = section
        sought = .section(section)
        if section == .personal {
            chosen = nil
        }
    }

    public func choose(_ item: ItemID) {
        focus = nil
        if let place = edited.place(of: item) {
            follow(place)
        }
    }

    public func fillIn(_ item: ItemID) {
        focus = ResumeField(.text, of: item, in: .properties)
    }

    public func addSkill(_ name: String) {
        guard let spare = edited.skills.last(where: isSpare) else { return }
        draft.skills[id: spare.id].name = name
        choose(spare.id)
        sought = .item(spare.id)
    }

    public func missing(_ asked: [EngineStatus.MissingSkill]) -> [EngineStatus.MissingSkill] {
        asked.filter { !edited.hasSkill(named: $0.name) }
    }

    public func count(in section: ResumeSection) -> Int {
        switch section {
        case .personal, .summary: 0
        case .skills: count(edited.skills)
        case .experience: count(edited.experience)
        case .projects: count(edited.projects)
        case .education: count(edited.education)
        case .awards: count(edited.awards)
        case .volunteering: count(edited.volunteering)
        case .languages: count(edited.languages)
        case .certifications: count(edited.certifications)
        }
    }

    private func count(_ list: [Item<some ItemValue>]) -> Int {
        list.count { !isSpare($0) }
    }

    public func isSpare(_ item: Item<some ItemValue>) -> Bool {
        item.isBlank && file?.blanks.contains(item.id) != true
    }

    public func move(_ item: ItemID, to index: Int) {
        draft.move(item, to: index)
    }

    public func move(_ item: ItemID, by offset: Int) {
        draft.move(item, by: offset)
    }

    public func remove(_ item: ItemID) {
        let (before, wasChosen) = (edited, chosen == item)
        guard let place = before.place(of: item), !place.isBlank || place.next != nil else { return }
        draft.remove(item)
        notice = place.isBlank ? nil : .removed(item, name: place.name, before: before)
        if let focused = focus?.item, edited.place(of: focused) == nil {
            focus = wasChosen ? nil : place.next.map { ResumeField(.text, of: $0) }
        }
        if wasChosen, let neighbor = place.neighbor {
            chosen = neighbor
        }
    }

    public func moveCurrentItem(by offset: Int) {
        if let item = currentItem {
            move(item, by: offset)
            sought = .item(item)
        }
    }

    public func removeCurrentItem() {
        if let item = currentItem {
            remove(item)
        }
    }

    public func undoRemoval() {
        if case let .removed(item, _, before) = notice {
            draft = before
            if let place = before.place(of: item) {
                follow(place)
                sought = .item(item)
            }
        }
    }

    @discardableResult
    public func continueAfter(_ field: ResumeField) -> Bool {
        guard let next = next(after: field) else { return false }
        focus = next
        return true
    }

    private func next(after field: ResumeField) -> ResumeField? {
        guard let item = field.item, let place = edited.place(of: item) else { return nil }
        let isEntry = place.entry == item && !place.isBlank
        switch (field.key, field.place) {
        case (.text, _) where isEntry && place.section.firstDetail != nil:
            return place.section.firstDetail.map { ResumeField($0, of: item, in: field.place) }
        case (.title, .document) where place.section == .experience,
             (.end, .properties) where place.section == .experience:
            return ResumeField(.text, of: edited.experience[id: item].bullets.first?.id)
        case (.role, .document):
            return ResumeField(.summary, of: item)
        case (.text, _), (_, .document):
            return place.next.map { ResumeField(.text, of: $0, in: field.place) }
        case (_, .properties):
            return nil
        }
    }

    public func dismissNotice() {
        notice = nil
    }

    private var currentItem: ItemID? {
        if let focus {
            focus.item
        } else {
            chosen
        }
    }

    private func tidy() {
        let inUse = focus?.item.flatMap { item in edited.place(of: item).map { [item, $0.entry] } } ?? []
        let tidied = edited.withOneSpareItemInEachList(besides: file?.blanks ?? [], editing: Set(inUse))
        if tidied != edited {
            edited = tidied
        }
        if focus?.key != .fullName, edited.personal.name?.isBlank == true {
            edited.personal.name = nil
        }
        if let chosen, edited.place(of: chosen) == nil {
            chooseFirstExperience()
        }
    }

    private func chooseFirstExperience() {
        chosen = edited.experience.first { !isSpare($0) }?.id
    }

    private func followFocus() {
        guard let focus else { return }
        if let place = focus.item.flatMap(edited.place) {
            follow(place)
        } else {
            section = focus.key == .summary ? .summary : .personal
            if section == .personal {
                chosen = nil
            }
        }
        seek(focus)
    }

    private func follow(_ place: ItemPlace) {
        section = place.section
        if place.section.hasProperties {
            chosen = place.entry
        }
    }

    private func seek(_ field: ResumeField) {
        sought = switch field.place {
        case .document: .field(field)
        case .properties: field.item.map { .item($0) } ?? .section(.personal)
        }
    }

    private func compareWithFile() {
        hasChanges = file.map { !$0.isSame(as: edited) } ?? false
        if !hasChanges {
            refusal = nil
        }
    }

    private func synchronize() async {
        if isSaveDue {
            isSaveDue = false
            isSaving = true
            await write()
            isSaving = false
        }
        await read()
    }

    private func write() async {
        guard let file, hasChanges else { return }
        let sent = edited.withoutBlankItems(except: file.blanks)
        do throws(EngineError) {
            switch try await engine.saveResume(sent, over: file.version) {
            case let .saved(version):
                let problems = version == file.version ? file.problems : []
                self.file = File(version: version, resume: sent, blanks: file.blanks, problems: problems)
                refusal = nil
                compareWithFile()
                notice = hasChanges ? nil : .saved
            case .changed:
                refusal = nil
                isAskingToReload = true
            case let .invalid(messages):
                refusal = .invalid(messages.map { ResumeProblem($0, in: sent) })
            }
        } catch {
            Self.log.error("cv save: \(error.kind, privacy: .public)")
            refusal = .failed(error)
        }
    }

    private func read() async {
        do throws(EngineError) {
            let report = try await engine.readResume()
            let current = File(
                version: report.version, resume: report.resume, blanks: report.resume.blankItems,
                problems: report.problems.map { ResumeProblem($0, in: report.resume) },
            )
            if current.version == file?.version {
                disk = .asLoaded
            } else if !hasChanges || current.isSame(as: edited) {
                adopt(current)
            } else {
                disk = .changed
            }
        } catch {
            Self.log.error("cv show: \(error.kind, privacy: .public)")
            if case .failed = error {
                disk = .unreadable(error)
                if !hasChanges {
                    file = nil
                }
            } else if !isLoaded {
                disk = .unreadable(error)
            }
        }
    }

    private func adopt(_ current: File) {
        let isFirst = !isLoaded && sought == nil
        file = current
        focus = nil
        disk = .asLoaded
        isAskingToReload = false
        discardChanges()
        if isFirst {
            chooseFirstExperience()
            section = chosen == nil ? .personal : .experience
        }
    }
}
