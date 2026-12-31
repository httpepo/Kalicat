import KalicoCore
import SwiftUI

struct HealthCard: View {
    let model: KalicoModel
    let headline: Headline
    @State private var isConfirming = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: headline.symbol)
                .font(.system(size: 38))
                .foregroundStyle(headline.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(headline.title)
                    .font(.title2.weight(.semibold))
                Text(headline.summary)
                    .foregroundStyle(.secondary)
                if let message = headline.engineMessage {
                    EngineMessage(message)
                }
            }
            .readAsOneText()
            Spacer()
            if let status = model.status, let health = model.health {
                controls(status, health)
            }
        }
        .padding(16)
        .background(.quaternary.opacity(0.35), in: .rect(cornerRadius: 14))
    }

    @ViewBuilder
    private func controls(_ status: EngineStatus, _ health: Health) -> some View {
        if model.running != nil {
            ProgressView()
                .controlSize(.small)
                .accessibilityLabel("Aguarde")
        }
        Group {
            if health.canPause {
                if status.isPaused {
                    Button("Retomar envios", systemImage: "play.fill") { perform(.resume) }
                } else {
                    Button("Pausar envios", systemImage: "pause.fill") { perform(.pause) }
                }
            }
            Toggle("Kalicat ligado", isOn: Binding(
                get: { health.isOn },
                set: { isOn in
                    if isOn {
                        isConfirming = true
                    } else {
                        perform(.turnOff)
                    }
                },
            ))
            .toggleStyle(.switch)
            .labelsHidden()
            .confirmationDialog("Ligar o Kalicat?", isPresented: $isConfirming) {
                Button("Ligar") { perform(.turnOn) }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text(status.turnOnWarning)
            }
        }
        .disabled(model.running != nil)
    }

    private func perform(_ command: Command) {
        Task { await model.perform(command) }
    }
}
