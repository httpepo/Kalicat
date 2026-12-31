enum SettingsPage: String, CaseIterable, Identifiable {
    case general
    case look
    case model
    case access
    case accessibility
    case updates

    var id: Self {
        self
    }

    var title: String {
        switch self {
        case .general: "Geral"
        case .look: "Aparência"
        case .model: "Modelo de IA"
        case .access: "Acessos"
        case .accessibility: "Acessibilidade"
        case .updates: "Atualizações"
        }
    }

    var symbol: String {
        switch self {
        case .general: "power"
        case .look: "circle.lefthalf.filled"
        case .model: "cpu"
        case .access: "key"
        case .accessibility: "accessibility"
        case .updates: "arrow.down.circle"
        }
    }
}
