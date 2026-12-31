import AppKit
import KalicoCore
import SwiftUI

struct ResumeView: View {
    let model: KalicoModel
    @Bindable var resume: ResumeModel

    var body: some View {
        content
            .navigationTitle(Screen.resume.title)
            .navigationSubtitle(subtitle)
            .toolbar {
                ToolbarItemGroup {
                    Button("Descartar alterações", systemImage: "arrow.counterclockwise") {
                        resume.isAskingToReload = true
                    }
                    .disabled(!resume.hasChanges)
                    Button("Salvar") {
                        Task { await resume.save() }
                    }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut("s")
                    .disabled(!resume.hasChanges || resume.isSaving)
                }
            }
            .confirmationDialog(reloadTitle, isPresented: $resume.isAskingToReload) {
                switch resume.disk {
                case .asLoaded:
                    Button("Descartar", role: .destructive, action: reload)
                    Button("Cancelar", role: .cancel) {}
                case .changed:
                    Button("Carregar o arquivo", role: .destructive, action: reload)
                    Button("Manter na tela", role: .cancel) {}
                case .unreadable:
                    Button("Abrir o arquivo", action: openFile)
                    Button("Manter na tela", role: .cancel) {}
                }
            } message: {
                Text(reloadWarning)
            }
    }

    private var reloadTitle: String {
        switch resume.disk {
        case .asLoaded: "Descartar suas alterações?"
        case .changed: "O currículo mudou fora do app"
        case .unreadable: "O arquivo do currículo ficou com um erro"
        }
    }

    private var reloadWarning: String {
        switch resume.disk {
        case .asLoaded:
            "O currículo volta a ser o que está salvo."
        case .changed:
            "Nada foi salvo por cima. Se você carregar o arquivo, suas alterações se perdem. Para guardar alguma, "
                + "mantenha na tela e copie antes."
        case .unreadable:
            "Nada foi salvo. Corrija o arquivo para voltar a salvar. Suas alterações continuam na tela."
        }
    }

    private func reload() {
        Task { await resume.reload() }
    }

    private func openFile() {
        let file = model.home.url(of: .masterCV)
        if !NSWorkspace.shared.open(file) {
            NSWorkspace.shared.activateFileViewerSelecting([file])
        }
    }

    @ViewBuilder
    private var content: some View {
        if resume.isLoaded {
            editor
        } else if case let .unreadable(error) = resume.disk {
            ContentUnavailableView {
                Label("O currículo não abriu", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error.explanation)
            } actions: {
                if case .failed = error {
                    Button("Abrir o arquivo", action: openFile)
                } else {
                    Button("Tentar de novo") {
                        Task { await resume.refresh() }
                    }
                }
            }
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var editor: some View {
        VStack(spacing: 0) {
            ResumeNotices(resume: resume, openFile: openFile)
            HStack(spacing: 0) {
                List(ResumeSection.allCases, selection: Binding(
                    get: { resume.section }, set: { resume.section = $0 ?? resume.section },
                )) { section in
                    Text(section.title)
                }
                .frame(width: 170)
                Divider()
                ResumeForm(resume: resume)
            }
            ResumeNoticeBar(resume: resume, isOn: model.health?.isOn == true)
        }
        .onDisappear { resume.dismissNotice() }
    }

    private var subtitle: String {
        if resume.isSaving {
            "Salvando…"
        } else {
            resume.hasChanges ? "Alterações não salvas" : ""
        }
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
