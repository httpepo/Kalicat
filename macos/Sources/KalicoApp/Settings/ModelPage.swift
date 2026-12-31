import KalicoCore
import SwiftUI

struct ModelPage: View {
    let model: KalicoModel
    @Environment(SettingsModel.self) private var settings
    @Environment(ModelConnection.self) private var server

    var body: some View {
        SettingsColumn(
            page: .model,
            lead: "O modelo lê cada vaga, compara com seu currículo e adapta o texto. Ele roda no oMLX, neste Mac.",
        ) {
            WithSettings(home: model.home) { current in
                ServerCard(health: ModelHealth(server, current.model), settings: current.model)
                models(current.model)
                SettingGroup(title: "Conexão") {
                    AddressRow(title: "Endereço", address: current.model.baseUrl) {
                        settings.change(.modelAddress($0))
                    }
                    .tellsRefusal(of: .modelAddress)
                    KeyRow(model: model, hasKey: current.model.hasKey)
                    SettingRow(
                        title: "Esperar a resposta por até", detail: "Um modelo grande demora mais para responder.",
                    ) {
                        QuantityStepper(
                            "Tempo de espera", current.model.answerTimeout, text: current.model.answerTime,
                        ) {
                            settings.change(.answerTimeout(seconds: $0))
                        }
                    }
                    .tellsRefusal(of: .answerTimeout)
                    SecondModelRows(address: current.model.rerankerUrl)
                }
            }
        }
        .task(id: settings.saved?.model.baseUrl) {
            if settings.saved != nil {
                await server.check()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if let current = settings.saved, ModelHealth(server, current.model) != .ready {
                Task { await server.check() }
            }
        }
    }

    private func models(_ current: EngineSettings.Model) -> some View {
        SettingGroup(title: "Modelo em uso", note: ModelChoice.note(on: server.list, chosen: current.chatModel)) {
            ForEach(ModelChoice.all(in: server.list, chosen: current.chatModel)) { choice in
                ChoiceRow(
                    title: choice.name, detail: choice.detail, isMonospaced: true,
                    isChosen: choice.name == current.chatModel,
                ) {
                    if choice.name != current.chatModel {
                        settings.change(.model(choice.name))
                    }
                }
            }
        }
        .tellsRefusal(of: .model)
    }
}

private struct ServerCard: View {
    let health: ModelHealth
    let settings: EngineSettings.Model
    @State private var wasTested = false
    @Environment(ModelConnection.self) private var server

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                state
                buttons
            }
            VStack(alignment: .leading, spacing: 12) {
                state
                buttons
            }
        }
        .padding(19)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 18)
        .onChange(of: health) {
            if health != .checking {
                AccessibilityNotification.Announcement(title).post()
            }
        }
    }

    private var title: String {
        health == .ready && wasTested ? "O oMLX respondeu" : health.title
    }

    private var state: some View {
        HStack(spacing: 16) {
            Eye(mood: health.mood)
                .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .lettering(.reading, .semibold)
                    .foregroundStyle(.title)
                Text(health.detail(settings))
                    .lettering(.body)
                    .foregroundStyle(.textSecondary)
                if let reason = health.reason(server.list) {
                    EngineMessage(reason)
                }
            }
            .readAsOneText()
            .frame(idealWidth: 220, maxWidth: .infinity, alignment: .leading)
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            ModelAppButton()
            Button("Testar") {
                Task {
                    await server.check()
                    wasTested = true
                }
            }
            .disabled(health == .checking)
        }
        .buttonStyle(.pill())
    }
}

private struct ModelAppButton: View {
    private static let identifier = "app.omlx"
    private static let site = URL(string: "https://github.com/jundot/omlx")

    var body: some View {
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.identifier) {
            Button("Abrir o oMLX", systemImage: "arrow.up.forward.square") { NSWorkspace.shared.open(app) }
        } else if let site = Self.site {
            Button("Baixar o oMLX", systemImage: "arrow.down.circle") { NSWorkspace.shared.open(site) }
        }
    }
}

private struct KeyRow: View {
    let model: KalicoModel
    let hasKey: Bool
    @State private var isChanging = false
    @State private var key = ""
    @State private var problem: (title: String, reason: String?)?
    @FocusState private var isFocused: Bool
    @Environment(\.textScale) private var scale
    @Environment(SettingsModel.self) private var settings
    @Environment(ModelConnection.self) private var server

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingRow(title: "Chave de acesso", detail: detail) {
                if isChanging {
                    HStack(spacing: 8) {
                        SecureField("", text: $key)
                            .accessibilityLabel("Nova chave do oMLX")
                            .lettering(.body)
                            .focused($isFocused)
                            .onSubmit(store)
                            .onExitCommand(perform: close)
                            .fieldBox(height: 32, hasProblem: problem != nil)
                            .frame(width: 170 * scale)
                        Button("Guardar", action: store)
                            .buttonStyle(.pill())
                            .disabled(!canStore)
                        Button("Cancelar", action: close)
                            .buttonStyle(.pill(.quiet))
                    }
                } else {
                    Button(hasKey ? "Trocar" : "Guardar uma chave", action: open)
                        .buttonStyle(.pill(.secondary, .small))
                }
            }
            if let problem {
                ProblemNote(title: problem.title, reason: problem.reason)
                    .padding(EdgeInsets(top: 0, leading: 16, bottom: 12, trailing: 16))
            }
        }
        .onChange(of: key) { problem = nil }
    }

    private var detail: String {
        if isChanging {
            "Copie da tela Security do oMLX."
        } else {
            hasKey ? "Guardada nas Chaves do Mac." : "Nenhuma chave guardada."
        }
    }

    private var canStore: Bool {
        !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !server.isChecking
    }

    private func open() {
        isChanging = true
        isFocused = true
    }

    private func close() {
        isChanging = false
        key = ""
        problem = nil
    }

    private func store() {
        guard canStore else { return }
        Task {
            guard await server.store(key: key) else {
                problem = ("A chave não foi guardada.", server.error?.explanation)
                await server.check()
                return
            }
            if server.list?.state == .unauthorized {
                problem = ("O oMLX recusou essa chave. Copie de novo da tela Security.", nil)
            } else {
                close()
            }
            await settings.refresh()
            await model.reload()
        }
    }
}

private struct SecondModelRows: View {
    let address: String
    @State private var isOn: Bool
    @State private var lastAddress: String
    @Environment(SettingsModel.self) private var settings

    init(address: String) {
        self.address = address
        isOn = !address.isEmpty
        lastAddress = address
    }

    var body: some View {
        SettingSwitch(
            title: "Ordenar as vagas com um segundo modelo",
            detail: "Opcional. Usa um servidor do llama.cpp com um modelo de reordenação.", isOn: $isOn,
        )
        .tellsRefusal(of: .rerankerAddress)
        .onChange(of: isOn) {
            let wanted = isOn ? lastAddress : ""
            if wanted != address {
                settings.change(.rerankerAddress(wanted))
            }
        }
        .onChange(of: address) {
            if !address.isEmpty {
                (isOn, lastAddress) = (true, address)
            }
        }
        if isOn {
            AddressRow(
                title: "Endereço do segundo modelo",
                detail: address.isEmpty ? "Ele só entra em uso depois que você escrever o endereço." : nil,
                address: address, example: "http://127.0.0.1:8080",
            ) {
                settings.change(.rerankerAddress($0))
            }
        }
    }
}

extension ModelHealth {
    fileprivate var mood: EyeMood {
        switch self {
        case .checking: .searching
        case .ready: .working
        case .silent: .asleep
        case .missing, .refused, .failed: .failed
        }
    }

    fileprivate func reason(_ list: ModelList?) -> String? {
        switch self {
        case .refused, .silent: list?.detail
        case .checking, .ready, .missing, .failed: nil
        }
    }
}
