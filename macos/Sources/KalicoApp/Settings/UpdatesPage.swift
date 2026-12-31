import KalicoCore
import SwiftUI

struct UpdatesPage: View {
    let version: String
    @Bindable var updates: UpdateModel

    var body: some View {
        SettingsColumn(page: .updates) {
            VersionCard(updates: updates, summary: summary)
            SettingGroup(title: "Como atualizar") {
                ForEach(UpdateChannel.allCases, id: \.self) { channel in
                    ChoiceRow(
                        title: channel.title, detail: channel.detail(updates.cameFromHomebrew),
                        isChosen: updates.channel == channel,
                    ) {
                        updates.channel = channel
                    }
                    .disabled(channel == .homebrew && !updates.cameFromHomebrew)
                }
            }
            SettingGroup {
                SettingSwitch(
                    title: "Procurar versões novas sozinho", detail: "Quando o app abre e a cada 6 horas.",
                    isOn: $updates.looksAlone,
                )
                SettingRow(title: "Procurar agora") {
                    HStack(spacing: 10) {
                        if updates.isAsking {
                            Text("Procurando…")
                                .lettering(.support)
                                .foregroundStyle(.textMuted)
                        }
                        Button("Procurar", action: look)
                            .buttonStyle(.pill(.secondary, .small))
                            .disabled(!updates.canAsk)
                    }
                }
                if let page = updates.releasesPage {
                    SettingRow(
                        title: "O que mudou em cada versão", detail: "As notas ficam na página de versões do GitHub.",
                    ) {
                        Button("Abrir no GitHub") { NSWorkspace.shared.open(page) }
                            .buttonStyle(.pill(.secondary, .small))
                    }
                }
            }
        }
    }

    private var summary: UpdateSummary {
        UpdateSummary(update: updates.update, latest: updates.latest, version: version)
    }

    private func look() {
        Task {
            await updates.lookAgain()
            AccessibilityNotification.Announcement(summary.title).post()
        }
    }
}

private struct VersionCard: View {
    let updates: UpdateModel
    let summary: UpdateSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 18) {
                AppTile(size: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.title)
                        .lettering(.title)
                        .foregroundStyle(.title)
                    Text(summary.detail)
                        .lettering(.body)
                        .monospacedDigit()
                        .foregroundStyle(.textSecondary)
                    if let reason = summary.reason {
                        EngineMessage(reason)
                    }
                }
                .readAsOneText()
                .frame(maxWidth: .infinity, alignment: .leading)
                action
            }
            progress
        }
        .padding(21)
        .card(radius: 18)
        .onChange(of: summary.title) { AccessibilityNotification.Announcement(summary.title).post() }
    }

    @ViewBuilder
    private var action: some View {
        switch updates.update?.step {
        case .available where updates.channel == .app:
            Button("Atualizar", action: updates.start)
                .buttonStyle(.pill(.primary))
        case .downloading:
            Button("Cancelar", action: updates.cancel)
                .buttonStyle(.pill())
        case .installed:
            Button("Sair e abrir", action: updates.quitAndOpen)
                .buttonStyle(.pill(.primary))
        case .failed:
            Button("Tentar de novo", action: updates.start)
                .buttonStyle(.pill(.primary))
        case .available, .installing, nil:
            EmptyView()
        }
    }

    @ViewBuilder
    private var progress: some View {
        if case let .downloading(fraction) = updates.update?.step {
            GlowBar(fraction: fraction)
                .accessibilityLabel("Download do Kalicat")
        } else if updates.update?.step == .available, let command = updates.channel.command {
            VStack(alignment: .leading, spacing: 8) {
                Text("Rode no Terminal. Depois, abra o Kalicat de novo.")
                    .lettering(.body)
                    .foregroundStyle(.textSecondary)
                CommandLineBox(command: command, isLarge: true) {
                    CopyButton(title: "Copiar comando", text: command)
                        .buttonStyle(.pill(.primary, .small))
                }
            }
        }
    }
}

extension UpdateChannel {
    fileprivate var title: String {
        switch self {
        case .app: "Pelo próprio app"
        case .homebrew: "Pelo Homebrew"
        }
    }

    fileprivate func detail(_ cameFromHomebrew: Bool) -> String {
        switch self {
        case .app: "Baixa a versão publicada no GitHub, confere a assinatura, troca o app e abre de novo."
        case .homebrew:
            cameFromHomebrew
                ? "Para quem instalou com o brew. O app avisa, e você atualiza no Terminal."
                : "Para quem instalou com o brew. Este Kalicat não foi instalado por ele."
        }
    }
}
