import KalicoCore
import ServiceManagement
import SwiftUI

struct AccessPage: View {
    let model: KalicoModel
    @State private var background = BackgroundAccess.read(in: .homeDirectory)
    @Environment(ModelConnection.self) private var server

    var body: some View {
        SettingsColumn(page: .access, lead: "O que o Kalicat usa neste Mac, e para quê.") {
            WithSettings(home: model.home) { current in
                SettingGroup(title: "Contas e permissões") {
                    MailRow(model: model, settings: current.mail)
                    BrowserRow(browser: current.browser)
                    keychain(current)
                    notifications(current.alerts)
                    backgroundRow
                    AccessRow(symbol: "folder", title: "Pasta dos dados", detail: model.home.folder.abbreviatedPath) {
                        Button("Abrir no Finder") { NSWorkspace.shared.open(model.home.folder) }
                    }
                }
            }
            SettingGroup(title: "Programas que ele usa") {
                ForEach(Program.all) { program in
                    ProgramRow(program: program, state: program.state(in: model.setup))
                }
            }
        }
        .task {
            if server.list == nil {
                await server.check()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            background = .read(in: .homeDirectory)
            if Program.all.contains(where: { $0.state(in: model.setup) == .missing }) {
                Task { await model.reload() }
            }
        }
    }

    private func keychain(_ current: EngineSettings) -> some View {
        AccessRow(
            symbol: "key", title: "Chaves do Mac", detail: "Guardam a senha do e-mail e a chave do oMLX.",
        ) {
            let asksForKey = server.list?.state == .unauthorized
            if let missing = current.missingSecrets(modelAsksForKey: asksForKey) {
                StateLabel(missing, current.mail.isConfigured && !current.mail.hasPassword ? .problem : .missing)
                if asksForKey, !current.model.hasKey {
                    Button("Abrir Modelo de IA") { model.settingsPage = .model }
                }
            } else {
                StateLabel("Permitido", .fine)
            }
        }
    }

    private func notifications(_ alerts: EngineSettings.Alerts) -> some View {
        AccessRow(
            symbol: "bell", title: "Notificações",
            detail: """
            Avisam quando algo foi enviado ou deu errado. Nos Ajustes do Mac, procure \(NotificationSettings.sender).
            """,
        ) {
            StateLabel(alerts.macNotification ? "Ligadas" : "Desligadas", alerts.macNotification ? .fine : .missing)
            Button("Abrir Ajustes do Mac", action: NotificationSettings.open)
        }
    }

    private var backgroundRow: some View {
        AccessRow(symbol: "clock", title: "Segundo plano", detail: background.detail) {
            StateLabel(background.label, background.kind)
            Button("Abrir Ajustes do Mac") { SMAppService.openSystemSettingsLoginItems() }
        }
    }
}

private struct BrowserRow: View {
    let browser: EngineSettings.Browser
    @State private var isChoosing = false
    @Environment(SettingsModel.self) private var settings

    var body: some View {
        AccessRow(symbol: "globe", title: browser.name, detail: detail) {
            StateLabel(isFound ? "Encontrado" : "Não encontrado", isFound ? .fine : .missing)
            if !browser.chromePath.isEmpty {
                Button("Usar o padrão") { settings.change(.chrome(path: "")) }
            }
            Button(isFound ? "Escolher outro" : "Escolher") { isChoosing = true }
        }
        .tellsRefusal(of: .chrome)
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.application, .unixExecutable]) { choice in
            if case let .success(file) = choice {
                settings.change(.chrome(path: Bundle(url: file)?.executableURL?.path ?? file.path))
            }
        }
        .fileDialogDefaultDirectory(.applicationDirectory)
        .fileDialogMessage("Escolha um navegador feito com o Chromium.")
        .fileDialogConfirmationLabel("Usar")
    }

    private var isFound: Bool {
        FileManager.default.isExecutableFile(atPath: browser.path)
    }

    private var detail: String {
        isFound
            ? "Abre os sites das vagas e preenche os formulários."
            : "Sem ele, o Kalicat baixa um Chromium no primeiro envio pelo site de uma empresa."
    }
}

private struct ProgramRow: View {
    let program: Program
    let state: Program.State
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AccessRow(symbol: program.symbol, title: program.name, detail: program.purpose) {
                StateLabel(program.label(state), kind)
            }
            if state == .missing {
                CommandLineBox(command: program.command) {
                    CopyButton(title: "Copiar", text: program.command)
                        .buttonStyle(.pill(.quiet, .small))
                }
                .frame(maxWidth: 330 * scale)
                .underAccessText(bottom: 10)
            }
        }
    }

    private var kind: StateLabel.Kind {
        switch state {
        case .installed: .fine
        case .checking, .unknown: .missing
        case .missing: program.isOptional ? .missing : .problem
        }
    }
}

@MainActor
private enum NotificationSettings {
    private static let pane = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")
    private static let senderIdentifier = "com.apple.ScriptEditor2"

    static let sender = NSWorkspace.shared.urlForApplication(withBundleIdentifier: senderIdentifier)
        .map { FileManager.default.displayName(atPath: $0.path) } ?? "Editor de Scripts"

    static func open() {
        if let pane {
            NSWorkspace.shared.open(pane)
        }
    }
}

extension BackgroundAccess {
    fileprivate var kind: StateLabel.Kind {
        switch self {
        case .allowed: .fine
        case .blocked: .problem
        case .off: .missing
        }
    }
}

extension Program {
    fileprivate var symbol: String {
        switch id {
        case .typst: "doc.text"
        case .pdftotext: "doc.text.magnifyingglass"
        default: "terminal"
        }
    }
}
