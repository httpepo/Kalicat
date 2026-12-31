import KalicoCore
import SwiftUI

struct StepPage<Content: View>: View {
    let title: String
    let text: String
    @ViewBuilder let content: Content
    @AccessibilityFocusState private var isTitleFocused: Bool
    @Environment(\.isUnderTheOpening) private var isUnderTheOpening

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            VStack(alignment: .leading, spacing: 11) {
                BalancedLines { Text(title) }
                    .lettering(.phrase)
                    .foregroundStyle(.title)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($isTitleFocused)
                Text(text)
                    .lettering(.reading)
                    .foregroundStyle(.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: isUnderTheOpening, initial: true) { isTitleFocused = !isUnderTheOpening }
    }
}

extension EnvironmentValues {
    @Entry var isUnderTheOpening = false
}

extension View {
    func takesTheKeyboard(_ take: @escaping () -> Void) -> some View {
        modifier(FirstField(take: take))
    }

    func announces(_ news: String?) -> some View {
        onChange(of: news, initial: true) {
            if let news {
                AccessibilityNotification.Announcement(news).post()
            }
        }
    }
}

private struct FirstField: ViewModifier {
    let take: () -> Void
    @Environment(\.accessibilityVoiceOverEnabled) private var isReadingTheTitle

    func body(content: Content) -> some View {
        content.onAppear {
            if !isReadingTheTitle {
                take()
            }
        }
    }
}

struct LabeledBlock<Content: View>: View {
    let title: String
    var note: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .lettering(.name)
                .foregroundStyle(.title)
                .accessibilityHidden(true)
            content
            if let note {
                Text(note)
                    .lettering(.support)
                    .foregroundStyle(.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct FailureCard<Action: View>: View {
    let failure: OnboardingModel.Failure
    @ViewBuilder let action: Action

    var body: some View {
        NoticeRow(
            kind: .problem, symbol: "exclamationmark.triangle", title: failure.title,
            detail: failure.reason.explanation, action: { action },
        )
        .card(radius: 14)
        .revealed(when: true)
        .announces("\(failure.title). \(failure.reason.explanation)")
    }
}

extension FailureCard where Action == EmptyView {
    init(failure: OnboardingModel.Failure) {
        self.init(failure: failure) { EmptyView() }
    }
}

private struct BalancedLines: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        guard let text = subviews.first else { return .zero }
        let greedy = text.sizeThatFits(proposal)
        var (tooNarrow, width) = (CGFloat.zero, greedy.width)
        while width - tooNarrow > 1 {
            let middle = (tooNarrow + width) / 2
            if text.sizeThatFits(ProposedViewSize(width: middle, height: nil)).height > greedy.height {
                tooNarrow = middle
            } else {
                width = middle
            }
        }
        return CGSize(width: width, height: greedy.height)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}
