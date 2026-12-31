import KalicoCore
import SwiftUI

struct HealthHero: View {
    let model: KalicoModel
    let phrasing: Phrasing
    let now: Double
    @State private var question: Question?
    @Environment(\.textScale) private var scale

    var body: some View {
        let headline = Headline(model, phrasing)
        HeroLayout(now: now, scale: scale) {
            SittingCat(mood: headline.mood)
            HeadlineText(headline: headline)
            HStack(spacing: 14) {
                if let status = model.status, let health = model.health {
                    controls(status, health)
                }
            }
            VStack(alignment: .trailing, spacing: 12) {
                if let status = model.status {
                    DayCount(status: status)
                }
            }
        }
        .asks($question)
    }

    @ViewBuilder
    private func controls(_ status: EngineStatus, _ health: Health) -> some View {
        Group {
            Toggle("Kalicat ligado", isOn: Binding(
                get: { health.isOn },
                set: { isOn in
                    if isOn {
                        question = Question(
                            title: "Ligar o Kalicat?", message: status.turnOnWarning, answer: "Ligar",
                        ) { perform(.turnOn) }
                    } else {
                        perform(.turnOff)
                    }
                },
            ))
            .toggleStyle(.eye(health.switchMood))
            if health.canPause {
                if status.isPaused {
                    Button("Retomar envios", systemImage: "play") { perform(.resume) }
                        .buttonStyle(.pill(.primary))
                        .help(status.pauseText(phrasing))
                } else {
                    Button("Pausar envios", systemImage: "pause") { perform(.pause) }
                        .buttonStyle(.pill())
                }
            }
        }
        .disabled(model.running != nil)
        if model.running != nil {
            SearchingLabel("Aguarde…")
        }
    }

    private func perform(_ command: Command) {
        Task { await model.perform(command) }
    }
}

private struct HeadlineText: View {
    let headline: Headline

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(headline.title)
                .lettering(.phrase)
                .foregroundStyle(.title)
                .padding(.bottom, 9)
            Text(headline.summary)
                .lettering(.reading)
                .foregroundStyle(.textSecondary)
            if let message = headline.engineMessage {
                Text(message)
                    .lettering(.support, isMonospaced: true)
                    .foregroundStyle(.danger)
                    .lineLimit(3)
                    .textSelection(.enabled)
                    .help(message)
            }
        }
        .readAsOneText()
        .onChange(of: headline.title) {
            AccessibilityNotification.Announcement(headline.title).post()
        }
    }
}

private struct DayCount: View {
    let status: EngineStatus

    var body: some View {
        Text("\(status.quota.submitted)")
            .lettering(.number)
            .foregroundStyle(.title)
            .accessibilityLabel(status.quotaText)
        Text(status.quotaLimitText)
            .lettering(.body)
            .foregroundStyle(.textSecondary)
            .accessibilityHidden(true)
    }
}

private struct SittingCat: View {
    nonisolated static let size = CGSize(width: 270, height: 236)
    private static let reach: CGFloat = 120
    private static let eye = CGPoint(x: 135, y: 150)

    let mood: EyeMood
    @State private var look = CGSize.zero
    @Environment(\.isStill) private var isStill

    var body: some View {
        Cat(mood: mood, look: isStill ? .zero : look)
            .frame(width: Self.size.width)
            .fixedSize()
            .frame(height: Self.size.height, alignment: .top)
            .clipped()
            .padding(Self.reach)
            .contentShape(.rect)
            .onContinuousHover { pointer in
                look = if case let .active(place) = pointer { Self.look(at: place) } else { .zero }
            }
            .padding(-Self.reach)
    }

    private static func look(at place: CGPoint) -> CGSize {
        let (x, y) = (place.x - reach - eye.x, place.y - reach - eye.y)
        let distance = max(hypot(x, y), 138)
        return CGSize(width: x / distance * 0.17, height: y / distance * 0.05)
    }
}

private struct HeroLayout: Layout {
    private static let headlineTop: CGFloat = 5
    private static let countTop: CGFloat = 1
    private static let height: CGFloat = 312
    private static let margin: CGFloat = 24
    private static let gap: CGFloat = 12
    private static let widestText: CGFloat = 500

    let now: Double
    let scale: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: frames(of: subviews, in: width)[0].maxY)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        for (subview, frame) in zip(subviews, frames(of: subviews, in: bounds.width)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(width: frame.width, height: nil),
            )
        }
    }

    private func frames(of subviews: Subviews, in width: CGFloat) -> [CGRect] {
        let count = subviews[3].sizeThatFits(.unspecified)
        let widest = min(width - 3 * Self.margin - count.width, Self.widestText * scale)
        let headline = subviews[1].sizeThatFits(ProposedViewSize(width: widest, height: nil))
        let controls = subviews[2].sizeThatFits(ProposedViewSize(width: width - 2 * Self.margin, height: nil))
        let texts = [
            CGRect(origin: CGPoint(x: Self.margin, y: Self.headlineTop), size: headline),
            CGRect(origin: CGPoint(x: Self.margin, y: Self.headlineTop + headline.height + 16), size: controls),
            CGRect(origin: CGPoint(x: width - Self.margin - count.width, y: Self.countTop), size: count),
        ]
        let shown = texts.filter { !$0.isEmpty }
        let track = width - DayLineView.margins.leading - DayLineView.margins.trailing
        let cat = DayPlacement.seat(
            SittingCat.size, around: DayLineView.margins.leading + track * now,
            in: Self.margin...(width - Self.margin),
            floor: shown.map { $0.maxY + Self.gap }.reduce(Self.height, max), clearOf: shown, gap: Self.gap,
        )
        return [cat] + texts
    }
}

extension Health {
    fileprivate var switchMood: EyeMood {
        switch self {
        case .off: .asleep
        case .paused: .paused
        case .elsewhere, .failed, .restarting, .running: .working
        }
    }
}
