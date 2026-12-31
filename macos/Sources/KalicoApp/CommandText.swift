import KalicoCore

extension CommandFailure {
    var title: String {
        switch command {
        case .importFolder: "Não foi possível copiar os dados"
        case .turnOn: "Não foi possível ligar o Kalicat"
        case .turnOff: "Não foi possível desligar o Kalicat"
        case .pause: "Não foi possível pausar os envios"
        case .resume: "Não foi possível retomar os envios"
        }
    }
}
