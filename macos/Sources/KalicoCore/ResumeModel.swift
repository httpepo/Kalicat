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
        case removed(String, before: Resume)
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
    public var isAskingToReload = false
    public private(set) var hasChanges = false
    public private(set) var isSaving = false
    public private(set) var disk = Disk.asLoaded
    public private(set) var refusal: Refusal?
    public private(set) var notice: Notice?
    private var file: File?
    private var edited = Resume()
    private var entries: [ResumeSection: ItemID] = [:]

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
        self.section = section
        if section == .skills {
            focus = edited.skills.last.map { ResumeField(.text, of: $0.id) }
        }
    }

    public func show(_ spot: ResumeSpot) {
        show(spot.section)
        if let entry = spot.entry {
            entries[spot.section] = entry
        }
        if let field = spot.field {
            focus = field
        }
    }

    public func entry(in list: [Item<some ItemValue>]) -> ItemID? {
        let entries = list.filter { !isSpare($0) }.map(\.id)
        return entries.first { $0 == self.entries[section] } ?? entries.first
    }

    public func open(_ entry: ItemID) {
        entries[section] = entry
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
        let before = edited
        guard let place = before.place(of: item), !place.isBlank || place.next != nil else { return }
        draft.remove(item)
        notice = place.isBlank ? nil : .removed(place.name, before: before)
        if let focused = focus?.item, edited.place(of: focused) == nil {
            focus = place.next.map { ResumeField(.text, of: $0) }
        }
    }

    public func moveFocusedItem(by offset: Int) {
        if let item = focus?.item {
            move(item, by: offset)
        }
    }

    public func removeFocusedItem() {
        if let item = focus?.item {
            remove(item)
        }
    }

    public func undoRemoval() {
        if case let .removed(_, before) = notice {
            draft = before
        }
    }

    public func continueAfter(_ item: ItemID) {
        if let detail = section.firstDetail, edited.entries(in: section).contains(item) {
            focus = ResumeField(detail, of: item)
        } else if let next = edited.place(of: item)?.next {
            focus = ResumeField(.text, of: next)
        }
    }

    public func dismissNotice() {
        notice = nil
    }

    private func tidy() {
        let kept = file?.blanks ?? []
        edited = edited.withOneSpareItemInEachList(besides: kept, editing: focus?.item)
        if let item = focus?.item, edited.entries(in: section).contains(item) {
            entries[section] = item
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
        file = current
        focus = nil
        disk = .asLoaded
        isAskingToReload = false
        discardChanges()
    }
}
