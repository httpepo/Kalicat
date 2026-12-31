extension Health {
    public var switchTitle: String {
        self == .running ? "O Kalicat está ligado" : title
    }

    public func switchDetail(_ status: EngineStatus, applicationsPerDay: Int, _ phrasing: Phrasing) -> String {
        switch self {
        case .running:
            "Busca vagas a cada hora e envia até \(Self.resumes(applicationsPerDay)) por dia, mesmo com o app fechado."
        case .paused: "A busca de vagas continua. Ligue “Enviar currículos” para voltar a enviar."
        case .off, .elsewhere, .inAnotherApp, .failed, .restarting: summary(status, phrasing)
        }
    }

    public static func turnOnWarning(applicationsPerDay: Int) -> String {
        "Ele vai buscar vagas a cada hora e enviar até \(resumes(applicationsPerDay)) por dia, mesmo com o app fechado."
    }

    private static func resumes(_ count: Int) -> String {
        Phrasing.count(count, "currículo", "currículos")
    }
}
