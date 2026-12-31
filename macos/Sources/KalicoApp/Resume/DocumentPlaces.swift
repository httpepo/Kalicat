import KalicoCore
import SwiftUI

final class DocumentPlaces {
    private static let fieldHeight: CGFloat = 90

    var mark = SectionMark()
    var keepsInPlace: (CGFloat) -> Void = { _ in }
    private(set) var scroll = ResumeScroll()
    private var held: ResumeTarget?
    private var frames: [ResumeTarget: CGRect] = [:]

    subscript(target: ResumeTarget) -> CGRect? {
        guard case let .field(field) = target else { return frames[target] }
        return frames[place(of: field)].map { place in
            CGRect(x: place.minX, y: place.minY, width: place.width, height: min(place.height, Self.fieldHeight))
        }
    }

    private func place(of field: ResumeField) -> ResumeTarget {
        field.item.map { .item($0) } ?? .section(field.key == .summary ? .summary : .personal)
    }

    func put(_ target: ResumeTarget, at frame: CGRect) {
        let shift = frame.minY - (frames[target]?.minY ?? frame.minY)
        frames[target] = frame
        guard held == target else { return }
        held = nil
        if shift != 0 {
            scroll.offset = scroll.offset(startingAt: scroll.offset + shift)
            keepsInPlace(scroll.offset)
        }
    }

    func hold(_ field: ResumeField) {
        hold(place(of: field))
    }

    func hold(_ target: ResumeTarget) {
        held = target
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
        guard let frame = self[target] else { return nil }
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
