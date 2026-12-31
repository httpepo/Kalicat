import AppKit
import KalicoCore
import SwiftUI

struct ResumeView: View {
    let model: KalicoModel
    @Bindable var resume: ResumeModel
    @Environment(Toaster.self) private var toaster

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: Screen.resume.title) {
                ResumeState(resume: resume)
            } trailing: {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        discardButton
                            .buttonStyle(.pill())
                        saveButton
                    }
                    HStack(spacing: 8) {
                        discardButton
                            .symbolSize(14, .semibold)
                            .buttonStyle(.icon(size: 32))
                            .help("Descartar alterações")
                        saveButton
                    }
                }
            }
            content
        }
        .sheet(isPresented: $resume.isAskingToReload) {
            ReloadDialog(resume: resume, openFile: openFile)
        }
        .onChange(of: resume.notice) { tell() }
    }

    private var discardButton: some View {
        Button("Descartar alterações", systemImage: "arrow.counterclockwise") { resume.isAskingToReload = true }
            .disabled(!resume.hasChanges)
    }

    private var saveButton: some View {
        Button("Salvar") {
            Task { await resume.save() }
        }
        .buttonStyle(.pill(.primary))
        .keyboardShortcut("s")
        .disabled(!resume.hasChanges || resume.isSaving)
    }

    @ViewBuilder
    private var content: some View {
        if resume.isLoaded {
            GeometryReader { space in
                ResumeColumns(
                    resume: resume, missing: resume.missing(model.status?.missingSkills ?? []), width: space.size.width,
                    openFile: openFile,
                )
            }
        } else if case let .unreadable(error) = resume.disk {
            BrokenResume(resume: resume, error: error, openFile: openFile)
        } else {
            SearchingLabel("Abrindo o currículo")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func tell() {
        switch resume.notice {
        case .saved:
            toaster.show(Toast(text: ResumeModel.savedText(isOn: model.health?.isOn == true)))
        case let .removed(_, name, _):
            toaster.show(Toast(text: ResumeModel.removedText(name), undo: Toast.Undo { resume.undoRemoval() }))
        case nil:
            toaster.dismiss()
        }
    }

    private func openFile() {
        let file = model.home.url(of: .masterCV)
        if !NSWorkspace.shared.open(file) {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        }
    }
}

private struct ResumeState: View {
    let resume: ResumeModel

    var body: some View {
        if resume.isSaving || resume.hasChanges {
            Text(resume.isSaving ? "Salvando…" : "Alterações não salvas")
                .lettering(.name)
                .foregroundStyle(resume.isSaving ? .textSecondary : .accentText)
                .lineLimit(1)
                .layoutPriority(1)
        }
    }
}

private struct ResumeColumns: View {
    private static let sidebar: CGFloat = 240
    private static let indexWidth: CGFloat = 196
    private static let leastWithIndex: CGFloat = 880
    private static let documentWidth: CGFloat = 560
    private static let propertiesWidth: CGFloat = 316
    private static let leastPropertiesWidth: CGFloat = 250

    let resume: ResumeModel
    let missing: [EngineStatus.MissingSkill]
    let width: CGFloat
    let openFile: () -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        HStack(spacing: 0) {
            if hasIndex {
                ResumeIndex(resume: resume)
                    .frame(width: indexWidth)
            }
            VStack(spacing: 0) {
                ResumeNotices(resume: resume, openFile: openFile)
                    .padding(.horizontal, margin - 16)
                ResumeDocument(resume: resume, margin: margin)
            }
            .focusSection()
            ResumeProperties(resume: resume, missing: missing, width: propertiesWidth)
                .frame(width: propertiesWidth)
                .focusSection()
        }
    }

    private var stretch: CGFloat {
        min(scale, 1.25)
    }

    private var hasIndex: Bool {
        width > Self.leastWithIndex * stretch
    }

    private var indexWidth: CGFloat {
        Self.indexWidth * stretch
    }

    private var margin: CGFloat {
        min(max(20, (width + Self.sidebar) * 0.04), 60)
    }

    private var propertiesWidth: CGFloat {
        let wanted = (Self.documentWidth + Self.propertiesWidth) * stretch
        let missing = max(wanted + (hasIndex ? indexWidth : 0) - width, 0)
        return max(Self.leastPropertiesWidth, Self.propertiesWidth * stretch * (1 - missing / wanted))
    }
}

private struct BrokenResume: View {
    let resume: ResumeModel
    let error: EngineError
    let openFile: () -> Void

    var body: some View {
        if case .failed = error {
            EmptyState(
                mood: .failed, title: "O currículo não abriu",
                text: "O arquivo tem um erro. Corrija o arquivo para voltar a editar aqui.",
            ) {
                EngineMessage(error.explanation)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 340)
                Button("Abrir o arquivo", action: openFile)
            }
        } else {
            EmptyState(mood: .failed, title: "O currículo não abriu", text: error.explanation) {
                Button("Tentar de novo") {
                    Task { await resume.refresh() }
                }
            }
        }
    }
}

private struct ReloadDialog: View {
    let resume: ResumeModel
    let openFile: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        switch resume.disk {
        case .asLoaded:
            Dialog(title: "Descartar suas alterações?", message: "O currículo volta a ser o que está salvo.") {
                keep("Cancelar")
                act("Descartar", .destructive, reload)
            }
        case .changed:
            Dialog(
                title: "O currículo mudou fora do app",
                message: "Nada foi salvo por cima. Se você carregar o arquivo, suas alterações se perdem. "
                    + "Para guardar alguma, mantenha na tela e copie antes.",
            ) {
                keep("Manter na tela")
                act("Carregar o arquivo", .destructive, reload)
            }
        case .unreadable:
            Dialog(
                title: "O arquivo do currículo ficou com um erro",
                message: "Nada foi salvo. Corrija o arquivo para voltar a salvar. "
                    + "Suas alterações continuam na tela.",
            ) {
                keep("Manter na tela")
                act("Abrir o arquivo", .primary, openFile)
            }
        }
    }

    private func keep(_ title: String) -> some View {
        Button(title, role: .cancel) { dismiss() }
            .buttonStyle(.pill())
            .keyboardShortcut(.cancelAction)
    }

    private func act(_ title: String, _ role: PillButtonStyle.Role, _ act: @escaping () -> Void) -> some View {
        Button(title) {
            dismiss()
            act()
        }
        .buttonStyle(.pill(role))
        .keyboardShortcut(.defaultAction)
    }

    private func reload() {
        Task { await resume.reload() }
    }
}

extension View {
    func savesResumeBeforeClosing(_ resume: ResumeModel, model: KalicoModel) -> some View {
        dismissalConfirmationDialog("Salvar as alterações do currículo?", shouldPresent: resume.hasChanges) {
            Button("Salvar", role: .cancel) {
                Task {
                    await resume.save()
                    if resume.hasChanges {
                        model.screen = .resume
                    } else {
                        NSApplication.shared.terminateOutsideTheCurrentTask()
                    }
                }
            }
            .keyboardShortcut(.defaultAction)
            Button("Descartar", role: .cancel) {
                resume.discardChanges()
                NSApplication.shared.terminateOutsideTheCurrentTask()
            }
            .keyboardShortcut("d")
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se você descartar, elas se perdem.")
        }
    }
}
