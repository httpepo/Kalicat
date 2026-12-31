import SwiftUI

enum Lettering {
    case number
    case phrase
    case headline
    case title
    case column
    case reading
    case long
    case name
    case body
    case support
    case detail

    var size: CGFloat {
        switch self {
        case .number: 52
        case .phrase: 38
        case .headline: 30
        case .title: 20
        case .column, .reading: 15
        case .long: 14
        case .name, .body: 13
        case .support: 12
        case .detail: 11
        }
    }

    var lineHeight: CGFloat {
        switch self {
        case .number: 52
        case .phrase: 42
        case .headline: 34
        case .title: 24
        case .column: 19
        case .reading: 23
        case .long: 22
        case .name, .body: 18
        case .support: 17
        case .detail: 15
        }
    }

    var tracking: CGFloat {
        switch self {
        case .phrase: -0.025
        case .headline: -0.02
        case .number, .title, .column: -0.01
        case .reading, .long, .name, .body, .support, .detail: 0
        }
    }

    fileprivate var isDisplay: Bool {
        switch self {
        case .number, .phrase, .headline, .title, .column: true
        case .reading, .long, .name, .body, .support, .detail: false
        }
    }

    var baseline: CGFloat {
        lineHeight / 2 + size * (isDisplay ? 0.33 : 0.378)
    }

    fileprivate var drop: CGFloat {
        lineHeight / 2 - size * (isDisplay ? 0.66 : 0.622)
    }

    func font(scale: CGFloat, weight: Font.Weight?) -> Font {
        switch self {
        case .number, .phrase, .headline: .custom("Gabarito-ExtraBold", fixedSize: size * scale)
        case .title, .column: .custom("Gabarito-Bold", fixedSize: size * scale)
        case .name: .system(size: size * scale, weight: weight ?? .semibold)
        case .reading, .long, .body, .support, .detail: .system(size: size * scale, weight: weight ?? .regular)
        }
    }
}

private struct LetteringModifier: ViewModifier {
    let lettering: Lettering
    let weight: Font.Weight?
    let isMonospaced: Bool
    @Environment(\.textScale) private var scale

    func body(content: Content) -> some View {
        let font = lettering.font(scale: scale, weight: weight)
        content
            .font(isMonospaced ? font.monospaced() : font)
            .tracking(lettering.tracking * lettering.size * scale)
            .lineHeight(.exact(points: lettering.lineHeight * scale))
            .baselineOffset(lettering.isDisplay ? 0 : -lettering.drop * scale)
            .offset(y: lettering.isDisplay ? lettering.drop * scale : 0)
    }
}

extension View {
    func lettering(_ lettering: Lettering, _ weight: Font.Weight? = nil, isMonospaced: Bool = false) -> some View {
        modifier(LetteringModifier(lettering: lettering, weight: weight, isMonospaced: isMonospaced))
    }

    func symbolSize(_ size: CGFloat, _ weight: Font.Weight = .medium) -> some View {
        modifier(SymbolSize(size: size, weight: weight))
    }
}

private struct SymbolSize: ViewModifier {
    let size: CGFloat
    let weight: Font.Weight
    @Environment(\.textScale) private var scale

    func body(content: Content) -> some View {
        content.font(.system(size: size * scale, weight: weight))
    }
}
