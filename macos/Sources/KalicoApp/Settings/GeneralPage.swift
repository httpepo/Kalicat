import KalicoCore
import SwiftUI

struct GeneralPage: View {
    let model: KalicoModel
    @Environment(SettingsModel.self) private var settings

    var body: some View {
        SettingsColumn(page: .general) {
            SwitchCard(model: model)
            WithSettings(home: model.home) { current in
                applications(current.application)
                alerts(current)
                SettingGroup(title: "Este Mac") {
                    SettingSwitch(
                        title: "Manter acordado na tomada",
                        detail: "Para não perder envios. Na bateria, o Mac dorme como sempre.",
                        isOn: settings.binding(current.application.keepAwake, SettingChange.keepsTheMacAwake),
                    )
                    .tellsRefusal(of: .keepsTheMacAwake)
                }
            }
        }
    }

    private func applications(_ current: EngineSettings.Application) -> some View {
        SettingGroup(title: "Envios") {
            SettingSwitch(
                title: "Enviar currículos", detail: "Desligado, a busca continua e os envios esperam.", isOn: sends,
            )
            .disabled(model.health?.canPause != true)
            SettingRow(title: "Envios por dia", detail: "O Kalicat para quando chega nesse número.") {
                QuantityStepper("Envios por dia", current.perDay, text: "\(current.maxPerDay)") {
                    settings.change(.applicationsPerDay($0))
                }
            }
            .tellsRefusal(of: .applicationsPerDay)
            SettingRow(title: "Tempo entre um envio e outro", detail: "O Kalicat sorteia um valor entre os dois.") {
                interval(current)
            }
            .tellsRefusal(of: .minutesBetweenApplications)
            SettingRow(
                title: "Esperar para tentar a mesma empresa",
                detail: "No mínimo 90 dias. Menos que isso parece spam para os sites.",
            ) {
                QuantityStepper("Espera por empresa", current.cooldown, text: "\(current.companyCooldownDays) dias") {
                    settings.change(.companyCooldownDays($0))
                }
            }
            .tellsRefusal(of: .companyCooldownDays)
        }
    }

    private func interval(_ current: EngineSettings.Application) -> some View {
        let shortest = QuantityStepper("Tempo mínimo", current.minInterval, text: "\(current.minIntervalMinutes) min") {
            settings.change(.minutesBetweenApplications($0 ... current.maxIntervalMinutes))
        }
        let longest = QuantityStepper("Tempo máximo", current.maxInterval, text: "\(current.maxIntervalMinutes) min") {
            settings.change(.minutesBetweenApplications(current.minIntervalMinutes ... $0))
        }
        let to = Text("a")
            .lettering(.body)
            .foregroundStyle(.textMuted)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                shortest
                to
                longest
            }
            VStack(alignment: .trailing, spacing: 8) {
                shortest
                HStack(spacing: 8) {
                    to
                    longest
                }
            }
        }
    }

    private func alerts(_ current: EngineSettings) -> some View {
        SettingGroup(title: "Avisos") {
            SettingSwitch(
                title: "Avisar no Mac", detail: "Um aviso por envio e por problema.",
                isOn: settings.binding(current.alerts.macNotification, SettingChange.macAlerts),
            )
            .tellsRefusal(of: .macAlerts)
            SettingSwitch(
                title: "Avisar por e-mail",
                detail: current.mail.isConfigured
                    ? "Chega no e-mail do Kalicat, com o currículo que foi enviado."
                    : "Só chega depois que você configurar o e-mail do Kalicat, em Acessos.",
                isOn: settings.binding(current.alerts.email, SettingChange.emailAlerts),
            )
            .tellsRefusal(of: .emailAlerts)
        }
    }

    private var sends: Binding<Bool> {
        Binding(
            get: {
                switch model.running {
                case .pause: false
                case .resume: true
                default: model.health?.canPause == true && model.status?.isPaused == false
                }
            },
            set: { isOn in
                Task { await model.perform(isOn ? .resume : .pause) }
            },
        )
    }
}

private struct SwitchCard: View {
    let model: KalicoModel
    @State private var question: Question?
    @Environment(SettingsModel.self) private var settings

    var body: some View {
        let headline = Headline(model)
        let texts = texts ?? (headline.title, headline.summary)
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 5) {
                Text(texts.title)
                    .lettering(.title)
                    .foregroundStyle(.title)
                Text(texts.detail)
                    .lettering(.body)
                    .foregroundStyle(.textSecondary)
                if let message = headline.engineMessage {
                    EngineMessage(message)
                }
            }
            .readAsOneText()
            .frame(maxWidth: .infinity, alignment: .leading)
            Toggle("Kalicat ligado", isOn: isOn)
                .toggleStyle(.eye(headline.mood))
                .labelsHidden()
                .disabled(model.status == nil)
        }
        .padding(EdgeInsets(top: 18, leading: 178, bottom: 18, trailing: 24))
        .frame(minHeight: 148)
        .background(alignment: .bottomLeading) {
            Cat(mood: headline.mood)
                .frame(width: 136)
                .offset(x: 22, y: 14)
        }
        .card(radius: 18)
        .asks($question)
    }

    private var texts: (title: String, detail: String)? {
        guard let status = model.status, let health = model.health, model.statusError == nil else { return nil }
        return (health.switchTitle, health.switchDetail(status, applicationsPerDay: limit(status), Phrasing()))
    }

    private var isOn: Binding<Bool> {
        Binding(
            get: {
                switch model.running {
                case .turnOn: true
                case .turnOff: false
                default: model.health?.isOn == true
                }
            },
            set: { isOn in
                if isOn {
                    ask()
                } else {
                    Task { await model.perform(.turnOff) }
                }
            },
        )
    }

    private func ask() {
        guard let status = model.status else { return }
        question = Question(
            title: "Ligar o Kalicat?", message: Health.turnOnWarning(applicationsPerDay: limit(status)),
            answer: "Ligar",
        ) {
            Task { await model.perform(.turnOn) }
        }
    }

    private func limit(_ status: EngineStatus) -> Int {
        settings.settings?.application.maxPerDay ?? status.quota.maxPerDay
    }
}

extension QuantityStepper {
    init(_ title: String, _ quantity: Quantity, text: String, set: @escaping (Int) -> Void) {
        self.init(
            title: title, text: text, lower: quantity.lower.map { value in { set(value) } },
            raise: quantity.higher.map { value in { set(value) } },
        )
    }
}

extension SettingsModel {
    func binding(_ value: Bool, _ change: @escaping (Bool) -> SettingChange) -> Binding<Bool> {
        Binding(get: { value }, set: { self.change(change($0)) })
    }
}
