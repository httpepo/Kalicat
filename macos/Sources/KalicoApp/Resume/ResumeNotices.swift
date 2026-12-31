import KalicoCore
import SwiftUI

struct ResumeNotices: View {
    let resume: ResumeModel
    let openFile: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            diskNotice
            if case let .failed(error) = resume.refusal {
                CardRow(
                    symbol: "exclamationmark.triangle.fill", color: .red, title: "Não foi possível salvar o currículo",
                    detail: "Suas alterações continuam na tela.",
                ) {
                    EngineMessage(error.explanation)
                } action: {
                    Button("Tentar de novo") {
                        Task { await resume.save() }
                    }
                }
            }
            if !resume.problems.isEmpty {
                ProblemsCard(resume: resume, openFile: openFile)
            }
        }
        .padding([.horizontal, .top], hasNotices ? 16 : 0)
    }

    private var hasNotices: Bool {
        resume.disk != .asLoaded || resume.refusal != nil || !resume.problems.isEmpty
    }

    @ViewBuilder
    private var diskNotice: some View {
        switch resume.disk {
        case .changed:
            CardRow(
                symbol: "doc.badge.clock", color: .orange, title: "O currículo mudou fora do app",
                detail: "Suas alterações continuam na tela, mas não dá para salvar por cima. "
                    + "Copie o que quiser guardar.",
                note: {},
            ) {
                Button("Carregar o arquivo") { resume.isAskingToReload = true }
            }
        case let .unreadable(error):
            CardRow(
                symbol: "exclamationmark.triangle.fill", color: .red, title: "O arquivo do currículo ficou com um erro",
                detail: "Suas alterações continuam na tela. Corrija o arquivo para voltar a salvar.",
            ) {
                EngineMessage(error.explanation)
            } action: {
                Button("Abrir o arquivo", action: openFile)
            }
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
        VStack(alignment: .leading, spacing: 8) {
            Label {
                VStack(alignment: .leading, spacing: 1) {
                    Text(resume.problemsTitle)
                        .fontWeight(.medium)
                    Text(resume.problemsAdvice)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundStyle(.red)
            }
            .readAsOneText()
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(Array(resume.problems.enumerated()), id: \.offset) { _, problem in
                        HStack(alignment: .firstTextBaseline) {
                            Text(problem.text)
                                .textSelection(.enabled)
                            Spacer()
                            if let spot = problem.spot {
                                Button(spot.section.title) { resume.show(spot) }
                                    .accessibilityLabel("Ir para \(spot.section.title)")
                            } else {
                                Button("Abrir o arquivo", action: openFile)
                            }
                        }
                    }
                }
                .controlSize(.small)
                .onGeometryChange(for: CGFloat.self, of: \.size.height, action: { height = $0 })
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(height, Self.mostHeight))
        }
        .padding(12)
        .background(.background, in: .rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(.separator)
        }
    }
}

struct ResumeNoticeBar: View {
    let resume: ResumeModel
    let isOn: Bool

    var body: some View {
        if let notice = resume.notice {
            HStack(spacing: 10) {
                switch notice {
                case .saved:
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .accessibilityHidden(true)
                    Text(ResumeModel.savedText(isOn: isOn))
                    Spacer()
                case let .removed(name, _):
                    Text("Você removeu \(name).")
                        .help(name)
                        .lineLimit(1)
                    Spacer()
                    Button("Desfazer") { resume.undoRemoval() }
                        .keyboardShortcut("z")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
        }
    }
}
