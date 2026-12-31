import KalicoCore
import SwiftUI

final class DocumentPlaces {
    var mark = SectionMark()
    var keepsInPlace: (CGFloat) -> Void = { _ in }
    private(set) var scroll = ResumeScroll()
    private var held: (target: ResumeTarget, height: CGFloat)?
    private var frames: [ResumeTarget: CGRect] = [:]

    subscript(target: ResumeTarget) -> CGRect? {
        frames[target]
    }

    func put(_ target: ResumeTarget, at frame: CGRect) {
        frames[target] = frame
        if let held, held.target == target {
            self.held = nil
            keepsInPlace(scroll.offset(startingAt: frame.minY - held.height))
        }
    }

    func hold(_ target: ResumeTarget) {
        held = frames[target].map { (target, $0.minY - scroll.offset) }
    }

    func follow(_ scroll: ResumeScroll) {
        if scroll.offset != self.scroll.offset {
            held = nil
        }
        self.scroll = scroll
    }

    var sectionInView: ResumeSection {
        scroll.section(among: Dictionary(uniqueKeysWithValues: ResumeSection.allCases.compactMap { section in
            frames[.section(section)].map { (section, $0.minY) }
        }))
    }

    func offset(showing target: ResumeTarget) -> CGFloat? {
        guard let frame = frames[target] else { return nil }
        return if case .section = target {
            scroll.offset(startingAt: frame.minY - 12)
        } else {
            scroll.offset(showing: frame)
        }
    }
}

extension EnvironmentValues {
    @Entry var documentPlaces: DocumentPlaces?
}

extension CoordinateSpaceProtocol where Self == NamedCoordinateSpace {
    static var document: Self { .named("resume document") }
}

extension View {
    func hasPlace(_ target: ResumeTarget) -> some View {
        modifier(HasPlace(target: target))
    }
}

private struct HasPlace: ViewModifier {
    let target: ResumeTarget
    @Environment(\.documentPlaces) private var places

    func body(content: Content) -> some View {
        content.onGeometryChange(for: CGRect.self, of: { $0.frame(in: .document) }) { places?.put(target, at: $0) }
    }
}
