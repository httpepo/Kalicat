import KalicoCore
import SwiftUI

final class DocumentPlaces {
    var mark = SectionMark()
    var scroll = ResumeScroll()
    private var frames: [ResumeTarget: CGRect] = [:]

    subscript(target: ResumeTarget) -> CGRect? {
        get { frames[target] }
        set { frames[target] = newValue }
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
        content.onGeometryChange(for: CGRect.self, of: { $0.frame(in: .document) }, action: { places?[target] = $0 })
    }
}
