import KalicoCore
import SwiftUI

struct HelloStep: View {
    let onboarding: OnboardingModel
    let updates: UpdateModel
    @Environment(\.isUnderTheOpening) private var isUnderTheOpening

    var body: some View {
        VStack(alignment: .leading, spacing: 23) {
            Wordmark(height: 34)
            StepPage(
                title: "Um gato que procura emprego por você",
                text: "Ele busca vagas a cada hora, adapta seu currículo para cada uma e envia sozinho. "
                    + "Tudo roda neste Mac.",
            ) {
                VStack(alignment: .leading, spacing: 14) {
                    Button("Começar", action: onboarding.next)
                        .buttonStyle(.pill(.primary, .large))
                        .keyboardShortcut(isUnderTheOpening ? nil : .defaultAction)
                    Text("São 5 passos. Dá para mudar tudo depois, em Configurações.")
                        .lettering(.support)
                        .foregroundStyle(.textMuted)
                }
                if let update = updates.update {
                    UpdateRow(update: update, updates: updates)
                }
            }
        }
    }
}

struct RunningStep: View {
    let leave: () -> Void

    var body: some View {
        StepPage(
            title: "O Kalicat está funcionando", text: "A primeira busca começou. Pode fechar o app, ele continua.",
        ) {
            Button("Ver o Status", action: leave)
                .buttonStyle(.pill(.primary, .large))
                .keyboardShortcut(.defaultAction)
        }
    }
}
