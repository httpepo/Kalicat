import KalicoCore
import SwiftUI

struct SourceStep: View {
    let onboarding: OnboardingModel
    let leave: (Screen) -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        StepPage(
            title: "De onde vem seu currículo?",
            text: "O Kalicat só usa o que está escrito nele. Nunca inventa uma experiência.",
        ) {
            VStack(spacing: 10) {
                ForEach(onboarding.sources, id: \.self) { source in
                    let isChosen = source == onboarding.source
                    SourceCard(
                        title: title(of: source), detail: detail(of: source), mood: mood(of: source),
                        isChosen: isChosen,
                    ) { choose(source) }
                        .opacity(isChosen || onboarding.canChooseSource ? 1 : 0.5)
                }
            }
            .disabled(!onboarding.canChooseSource)
            .allowsHitTesting(onboarding.canChooseSource)
            .background {
                Color.clear
                    .focusable(onboarding.canChooseSource)
                    .focused($isFocused)
                    .focusEffectDisabled()
                    .onMoveCommand(perform: move)
                    .takesTheKeyboard { isFocused = true }
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Origem dos dados")
            if let failure = onboarding.failure {
                FailureCard(failure: failure) {
                    if onboarding.hasData {
                        Button("Entrar sem ligar") { leave(.status) }
                    }
                }
            }
            Text(
                onboarding.hasData
                    ? "Seus dados já estão no app. A pasta original continua como está."
                    : "A pasta original continua como está.",
            )
            .lettering(.support)
            .foregroundStyle(.textMuted)
        }
    }

    private func title(of source: OnboardingModel.Source) -> String {
        switch source {
        case .found: "Usar os dados que você já tem"
        case .other: onboarding.foundFolder == nil ? "Escolher uma pasta" : "Escolher outra pasta"
        case .examples: "Começar do zero"
        }
    }

    private func detail(of source: OnboardingModel.Source) -> String {
        if isWorking(source) {
            return onboarding.hasData ? "Lendo seus dados…" : "Copiando seus dados…"
        }
        return switch source {
        case .found: onboarding.foundFolder?.abbreviatedPath ?? ""
        case .other: onboarding.otherFolder?.abbreviatedPath ?? "Uma pasta do Kalicat, com config e data dentro."
        case .examples: "Com arquivos de exemplo para você preencher."
        }
    }

    private func mood(of source: OnboardingModel.Source) -> EyeMood {
        if isWorking(source) {
            .searching
        } else {
            source == onboarding.source ? .open(1) : .asleep
        }
    }

    private func isWorking(_ source: OnboardingModel.Source) -> Bool {
        source == onboarding.source && onboarding.isWorking
    }

    private func choose(_ source: OnboardingModel.Source) {
        onboarding.choose(source)
        if source == .other {
            onboarding.isChoosingFolder = true
        }
    }

    private func move(_ direction: MoveCommandDirection) {
        switch direction {
        case .up: onboarding.moveChoice(by: -1)
        case .down: onboarding.moveChoice(by: 1)
        case .left, .right: break
        @unknown default: break
        }
    }
}

private struct SourceCard: View {
    let title: String
    let detail: String
    let mood: EyeMood
    let isChosen: Bool
    let choose: () -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14)
        Button(action: choose) {
            HStack(spacing: 14) {
                Eye(mood: mood)
                    .frame(width: 24 * scale, height: 24 * scale)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .lettering(.long, .semibold)
                        .foregroundStyle(.title)
                    Text(detail)
                        .lettering(.body)
                        .foregroundStyle(.textSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 17)
            .padding(.vertical, 15)
        }
        .buttonStyle(.row(radius: 14, hover: .raised))
        .background(.card, in: shape)
        .overlay {
            shape
                .inset(by: isChosen ? -1 : 0)
                .strokeBorder(isChosen ? .accentText : .line, lineWidth: isChosen ? 2 : 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
