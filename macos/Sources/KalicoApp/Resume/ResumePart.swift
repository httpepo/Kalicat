import KalicoCore
import SwiftUI

@MainActor
@dynamicMemberLookup
struct ResumePart<Value: Equatable>: @MainActor Equatable {
    let resume: ResumeModel
    let path: WritableKeyPath<Resume, Value>
    let value: Value

    static func == (one: Self, other: Self) -> Bool {
        one.value == other.value && one.path == other.path
    }

    subscript<Part: Equatable>(dynamicMember part: WritableKeyPath<Value, Part>) -> ResumePart<Part> {
        ResumePart<Part>(resume: resume, path: path.appending(path: part), value: value[keyPath: part])
    }

    subscript<Element: ItemValue>(item id: ItemID) -> ResumePart<Element> where Value == [Item<Element>] {
        self[dynamicMember: \.[id: id]]
    }

    var current: Value {
        resume.draft[keyPath: path]
    }

    func write(_ value: Value) {
        resume.draft[keyPath: path] = value
    }

    func isWritten(as typed: Value) -> Bool {
        var draft = resume.draft
        draft[keyPath: path] = typed
        return draft[keyPath: path] == value
    }
}

extension ResumePart<Resume> {
    init(_ resume: ResumeModel) {
        self.init(resume: resume, path: \.self, value: resume.draft)
    }
}
