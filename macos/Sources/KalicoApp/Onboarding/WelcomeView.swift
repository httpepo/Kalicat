import KalicoCore
import SwiftUI

struct WelcomeView: View {
    private static let mostNarrow: CGFloat = 980
    private static let ringRoom: CGFloat = 6
    private static let scrollerRoom: CGFloat = 24

    let model: KalicoModel
    @State private var onboarding: OnboardingModel
    @State private var pointer = Pointer()

    init(model: KalicoModel) {
        self.model = model
        onboarding = OnboardingModel(
            engine: model.engine, home: model.home, foundFolder: KalicoHome.existingProject(in: .homeDirectory),
            examples: model.examples,
            bringData: { folder throws(EngineError) in _ = try await model.perform(.importFolder(folder))?.get() },
            turnOn: { () throws(EngineError) in _ = try await model.perform(.turnOn)?.get() },
        )
    }

    var body: some View {
        GeometryReader { window in
            if window.size.width > Self.mostNarrow {
                wide(window.size)
            } else {
                narrow(window.size)
            }
        }
        .environment(\.isUnderTheOpening, model.isOpening)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Boas-vindas")
        .background {
            Color.clear
                .contentShape(.rect)
                .gesture(WindowDragGesture())
        }
        .coordinateSpace(.named(Pointer.space))
        .onContinuousHover(coordinateSpace: .named(Pointer.space)) { phase in pointer.follow(phase) }
        .fileImporter(isPresented: $onboarding.isChoosingFolder, allowedContentTypes: [.folder]) { choice in
            if case let .success(folder) = choice {
                onboarding.use(folder)
            }
        }
        .windowFrame()
    }

    private func wide(_ window: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            WatchingCat(mood: onboarding.step.mood, pointer: pointer)
                .frame(width: min(window.width * 0.66, window.height * 1.06))
                .offset(x: window.width * -0.095, y: window.height * 0.03)
            VStack(spacing: 0) {
                StepNumber(step: onboarding.step)
                CenteredScroll(
                    page: onboarding.step.number,
                    margins: EdgeInsets(top: 24, leading: Self.ringRoom, bottom: 24, trailing: Self.scrollerRoom),
                ) { step }
                    .padding(EdgeInsets(top: 0, leading: -Self.ringRoom, bottom: 0, trailing: -Self.scrollerRoom))
                StepBar(onboarding: onboarding, leave: leave)
            }
            .padding(EdgeInsets(top: 26, leading: 0, bottom: 34, trailing: 64))
            .frame(width: min(max(window.width * 0.4, 440), 560))
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private func narrow(_ window: CGSize) -> some View {
        VStack(spacing: 0) {
            CenteredScroll(
                page: onboarding.step.number, margins: EdgeInsets(top: 16, leading: 24, bottom: 16, trailing: 24),
            ) {
                WatchingCat(mood: onboarding.step.mood, pointer: pointer)
                    .frame(width: min(window.height * 0.3, 250))
                StepNumber(step: onboarding.step)
                    .padding(.bottom, 24)
                step
            }
            StepBar(onboarding: onboarding, leave: leave)
                .padding(.horizontal, 24)
        }
        .padding(EdgeInsets(top: 28, leading: 0, bottom: 28, trailing: 0))
    }

    private var step: some View {
        VStack(alignment: .leading, spacing: 26) {
            StepView(onboarding: onboarding, leave: leave)
            if let update = model.updates.update, onboarding.step.number == nil || update.step != .available {
                UpdateRow(update: update, updates: model.updates)
                    .card(radius: 14)
            }
        }
    }

    private func leave(to screen: Screen) {
        model.isShowingFailure = false
        model.finishOnboarding(showing: screen)
    }
}

extension OnboardingModel.Step {
    fileprivate var mood: EyeMood {
        switch self {
        case .hello: .asleep
        case .source: .open(0.24)
        case .model: .open(0.42)
        case .mail: .open(0.6)
        case .search: .open(0.78)
        case .summary: .open(0.88)
        case .running: .working
        }
    }
}

private struct StepNumber: View {
    let step: OnboardingModel.Step
    @Environment(\.textScale) private var scale

    var body: some View {
        Color.clear
            .frame(height: 20 * scale)
            .overlay(alignment: .trailing) {
                if let number = step.number {
                    Text("Passo \(number) de 5")
                        .lettering(.body)
                        .monospacedDigit()
                        .foregroundStyle(.textMuted)
                }
            }
    }
}

private struct StepView: View {
    let onboarding: OnboardingModel
    let leave: (Screen) -> Void

    var body: some View {
        switch onboarding.step {
        case .hello: HelloStep(onboarding: onboarding)
        case .source: SourceStep(onboarding: onboarding, leave: leave)
        case let .model(answers): ModelStep(onboarding: onboarding, answers: answers)
        case let .mail(answers): MailStep(onboarding: onboarding, answers: answers)
        case let .search(answers): SearchStep(onboarding: onboarding, answers: answers)
        case let .summary(answers, checks):
            SummaryStep(onboarding: onboarding, summary: answers.summary(checks), leave: leave)
        case .running: RunningStep { leave(.status) }
        }
    }
}
