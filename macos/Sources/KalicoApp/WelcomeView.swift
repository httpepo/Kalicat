import AppKit
import KalicoCore
import SwiftUI

struct WelcomeView: View {
    let model: KalicoModel
    @State private var project = KalicoHome.existingProject(in: .homeDirectory)
    @State private var isChoosingFolder = false

    var body: some View {
        VStack(spacing: 20) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .frame(width: 88, height: 88)
                .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text("Boas-vindas ao Kalicat")
                    .font(.largeTitle.weight(.semibold))
                Text("O Kalicat busca vagas e envia seu currículo.\nPara começar, ele precisa dos seus dados.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            VStack(spacing: 8) {
                if let project {
                    CardRow(
                        symbol: "folder.fill", color: .accentColor, title: "Usar os dados que você já tem",
                        detail: project.abbreviatedPath, note: {},
                    ) {
                        Button("Copiar") { bringData(from: project) }
                            .buttonStyle(.borderedProminent)
                    }
                }
                CardRow(
                    symbol: "folder.badge.questionmark", color: .accentColor, title: "Escolher outra pasta",
                    detail: "Uma pasta do Kalicat, com config e data dentro.", note: {},
                ) {
                    Button("Escolher…") { isChoosingFolder = true }
                }
                CardRow(
                    symbol: "doc.badge.plus", color: .accentColor, title: "Começar do zero",
                    detail: "Com arquivos de exemplo para você preencher.", note: {},
                ) {
                    Button("Começar") { bringData(from: model.examples) }
                }
            }
            .disabled(model.running != nil)
            outcome
            if let update = model.updates.update {
                UpdateRow(update: update, updates: model.updates)
            }
            Text("A pasta original continua como está. Depois da cópia, o que vale são os dados deste app.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: 520)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .fileImporter(isPresented: $isChoosingFolder, allowedContentTypes: [.folder]) { choice in
            if case let .success(folder) = choice {
                bringData(from: folder)
            }
        }
    }

    @ViewBuilder
    private var outcome: some View {
        if model.running != nil {
            ProgressView("Copiando seus dados…")
        } else if let failure = model.failure {
            CardRow(
                symbol: "exclamationmark.triangle.fill", color: .red, title: failure.title,
                detail: failure.error.explanation, note: {}, action: {},
            )
        }
    }

    private func bringData(from folder: URL) {
        Task {
            await model.perform(.importFolder(folder))
            if model.isReady {
                model.finishOnboarding(showing: .status)
            }
        }
    }
}
