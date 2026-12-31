import CoreGraphics

public struct ResumeScroll: Equatable, Sendable {
    private static let margin: CGFloat = 40

    public let offset: CGFloat
    private let viewport: CGFloat
    private let content: CGFloat

    public init(offset: CGFloat = 0, viewport: CGFloat = 0, content: CGFloat = 0) {
        self.offset = offset
        self.viewport = viewport
        self.content = content
    }

    private var room: CGFloat {
        max(content - viewport, 0)
    }

    public func section(among tops: [ResumeSection: CGFloat]) -> ResumeSection {
        let progress = room > 0 ? min(max(offset / room, 0), 1) : 0
        let line = offset + viewport * progress
        return ResumeSection.allCases.last { section in tops[section].map { $0 <= line } ?? false } ?? .personal
    }

    public func offset(startingAt top: CGFloat) -> CGFloat {
        min(max(top, 0), room)
    }

    public func offset(showing frame: CGRect) -> CGFloat {
        let isTaller = frame.height > viewport - 2 * Self.margin
        if frame.minY >= offset, frame.maxY <= offset + viewport {
            return offset
        } else if frame.minY < offset || isTaller {
            return offset(startingAt: frame.minY - Self.margin)
        } else {
            return offset(startingAt: frame.maxY + Self.margin - viewport)
        }
    }
}

public struct SectionMark: Sendable {
    private enum Aim {
        case followsTheScroll
        case heading(to: CGFloat)
        case stays(at: CGFloat)
    }

    private static let stay: CGFloat = 120

    private var aim = Aim.followsTheScroll

    public init() {}

    public mutating func head(to offset: CGFloat) {
        aim = .heading(to: offset)
    }

    public mutating func rest(at offset: CGFloat) {
        if case .heading = aim {
            aim = .stays(at: offset)
        }
    }

    public mutating func follows(_ offset: CGFloat) -> Bool {
        switch aim {
        case let .heading(target) where abs(offset - target) < 1: aim = .stays(at: target)
        case let .stays(place) where abs(offset - place) > Self.stay: aim = .followsTheScroll
        case .followsTheScroll, .heading, .stays: break
        }
        return if case .followsTheScroll = aim { true } else { false }
    }
}
