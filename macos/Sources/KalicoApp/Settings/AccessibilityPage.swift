import SwiftUI

struct AccessibilityPage: View {
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences
        SettingsColumn(page: .accessibility, lead: "A janela inteira muda enquanto você escolhe.") {
            Sample()
            SettingGroup(
                title: "Leitura",
                note: """
                Se o Mac já pede mais contraste ou menos movimento, o Kalicat obedece mesmo com a chave desligada.
                """,
            ) {
                SettingRow(title: "Tamanho do texto", detail: "De 90% a 150%.") { textSize }
                SettingSwitch(
                    title: "Mais contraste", detail: "Bordas e textos apagados ficam mais fortes.",
                    isOn: $preferences.hasMoreContrast,
                )
                SettingSwitch(
                    title: "Reduzir movimento",
                    detail: "O olho para de se mexer e a abertura vira uma imagem parada.",
                    isOn: $preferences.hasLessMotion,
                )
            }
            SettingGroup(title: "Teclado") {
                ForEach(Shortcut.all) { shortcut in
                    SettingRow(title: shortcut.title) {
                        HStack(spacing: 12) {
                            ForEach(shortcut.combinations, id: \.self) { Keycaps($0) }
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(shortcut.title)
                    .accessibilityValue(shortcut.spoken)
                    .accessibilityAddTraits(.isStaticText)
                }
            }
        }
    }

    private var textSize: some View {
        HStack(spacing: 8) {
            Button("Voltar a 100%", action: preferences.useUsualTextSize)
                .buttonStyle(.pill(.quiet, .small))
                .disabled(preferences.hasUsualTextSize)
            QuantityStepper(
                title: "Tamanho do texto", text: "\(preferences.textSize)%", width: QuantityStepper.settingWidth,
                lower: preferences.smallerText.map { size in { preferences.textSize = size } },
                raise: preferences.largerText.map { size in { preferences.textSize = size } },
            )
        }
    }
}

private struct Sample: View {
    @Environment(\.isStill) private var isStill
    @Environment(\.textScale) private var scale

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 26) {
                card
                    .frame(width: 320 * scale)
                eye
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 18) {
                card
                    .frame(maxWidth: 320 * scale)
                eye
            }
        }
        .padding(23)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 18, fill: .panel)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Amostra")
        .accessibilityValue(motion)
    }

    private var motion: String {
        isStill ? "O olho fica parado." : "O olho se mexe."
    }

    private var eye: some View {
        HStack(spacing: 14) {
            Eye(mood: .searching)
                .frame(width: 52, height: 52)
            Text(motion)
                .lettering(.support)
                .foregroundStyle(.textSecondary)
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                Monogram(name: "Lumen Bank")
                VStack(alignment: .leading, spacing: -2) {
                    Text("Lumen Bank")
                        .lettering(.name)
                        .foregroundStyle(.title)
                    Text("Senior iOS Engineer")
                        .lettering(.support)
                        .foregroundStyle(.textSecondary)
                }
            }
            line("envelope", "Quer conversar", "há 2 h", .support, .semibold)
                .foregroundStyle(.accentText)
            line("paperplane", "Greenhouse", "há 9 dias", .detail, .regular)
                .foregroundStyle(.textMuted)
        }
        .padding(13)
        .card()
    }

    private func line(
        _ symbol: String, _ text: String, _ time: String, _ lettering: Lettering, _ weight: Font.Weight,
    ) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol)
                .symbolSize(11)
                .frame(width: 14 * scale)
            Text(text)
                .lettering(lettering, weight)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(time)
                .lettering(.detail)
                .monospacedDigit()
        }
    }
}

private struct Shortcut: Identifiable {
    static let all = [
        Shortcut("Andar entre os cartões", ["←", "↑", "↓", "→"]),
        Shortcut("Fechar os detalhes do cartão", ["esc"]),
        Shortcut("Salvar o currículo", ["⌘", "S"]),
        Shortcut("Mover um item do currículo", ["⌃", "⌘", "↑"], ["⌃", "⌘", "↓"]),
        Shortcut("Remover um item do currículo", ["⌃", "⌘", "⌫"]),
        Shortcut("Desfazer a remoção", ["⌘", "Z"]),
        Shortcut("Buscar vagas", ["⌘", "F"]),
        Shortcut("Andar entre as vagas", ["↑", "↓"]),
        Shortcut("Escolher várias vagas", ["⇧", "↑"], ["⇧", "↓"]),
        Shortcut("Escolher todas as vagas", ["⌘", "A"]),
        Shortcut("Abrir a vaga escolhida", ["↩"]),
        Shortcut("Ir para Vagas, Candidaturas, Currículo ou Status", ["⌘", "1"], ["⌘", "2"], ["⌘", "3"], ["⌘", "4"]),
        Shortcut("Abrir as Configurações", ["⌘", ","]),
        Shortcut("Voltar das Configurações", ["esc"]),
    ]

    private static let names = [
        "←": "seta para a esquerda", "→": "seta para a direita", "↑": "seta para cima", "↓": "seta para baixo",
        "⌘": "Command", "⌃": "Control", "⇧": "Shift", "⌫": "Delete", "↩": "Return", "esc": "Escape", ",": "vírgula",
    ]

    let title: String
    let combinations: [[String]]

    private init(_ title: String, _ combinations: [String]...) {
        self.title = title
        self.combinations = combinations
    }

    var id: String {
        title
    }

    var spoken: String {
        combinations.map { keys in keys.map { Self.names[$0] ?? $0 }.joined(separator: " ") }.joined(separator: ", ")
    }
}
