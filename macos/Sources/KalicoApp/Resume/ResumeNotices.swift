import KalicoCore
import SwiftUI

struct ResumeNotices: View {
    let resume: ResumeModel
    let openFile: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            diskNotice
            if case let .failed(error) = resume.refusal {
                NoticeRow(
                    kind: .problem, symbol: "exclamationmark.triangle", title: "Não foi possível salvar o currículo",
                    detail: "Suas alterações continuam na tela.",
                ) {
                    EngineMessage(error.explanation)
                } action: {
                    Button("Tentar de novo") {
                        Task { await resume.save() }
                    }
                }
                .card()
            }
            if !resume.problems.isEmpty {
                ProblemsCard(resume: resume, openFile: openFile)
            }
        }
    }

    @ViewBuilder
    private var diskNotice: some View {
        switch resume.disk {
        case .changed:
            NoticeRow(
                kind: .decision, symbol: "clock.arrow.circlepath", title: "O currículo mudou fora do app",
                detail: "Suas alterações continuam na tela, mas não dá para salvar por cima. "
                    + "Copie o que quiser guardar.",
            ) {
                Button("Carregar o arquivo") { resume.isAskingToReload = true }
            }
            .card()
        case let .unreadable(error):
            NoticeRow(
                kind: .problem, symbol: "exclamationmark.triangle", title: "O arquivo do currículo ficou com um erro",
                detail: "Suas alterações continuam na tela. Corrija o arquivo para voltar a salvar.",
            ) {
                EngineMessage(error.explanation)
            } action: {
                Button("Abrir o arquivo", action: openFile)
            }
            .card()
        case .asLoaded:
            EmptyView()
        }
    }
}

private struct ProblemsCard: View {
    private static let mostHeight: CGFloat = 116

    let resume: ResumeModel
    let openFile: () -> Void
    @State private var height: CGFloat = 0

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Signal(kind: .problem, symbol: "exclamationmark.triangle")
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(resume.problemsTitle)
                        .lettering(.name)
                        .foregroundStyle(.title)
                    Text(resume.problemsAdvice)
                        .lettering(.support)
                        .foregroundStyle(.textSecondary)
                }
                .readAsOneText()
                ScrollView {
                    VStack(spacing: 12) {
                        ForEach(Array(resume.problems.enumerated()), id: \.offset) { _, problem in
                            HStack(spacing: 12) {
                                Text(problem.text)
                                    .lettering(.body)
                                    .foregroundStyle(.text)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                if let spot = problem.spot {
                                    Button(spot.section.title) { resume.show(spot) }
                                        .accessibilityLabel("Ir para \(spot.section.title)")
                                } else {
                                    Button("Abrir o arquivo", action: openFile)
                                }
                            }
                        }
                    }
                    .buttonStyle(.pill(.secondary, .small))
                    .onGeometryChange(for: CGFloat.self, of: \.size.height, action: { height = $0 })
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(height, Self.mostHeight))
            }
        }
        .padding(16)
        .card(radius: 14)
    }
}
