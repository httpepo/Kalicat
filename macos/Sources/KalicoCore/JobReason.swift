import Foundation

extension FoundJob {
    private static let longestName = 40
    private static let longestQuote = 120
    private static let quote = "“…”"

    public func explanation(_ details: JobDetails?, cooldownDays: Int, _ phrasing: Phrasing) -> String {
        switch status {
        case .new:
            known([
                "requeued after: ": "O Kalicat vai comparar esta vaga de novo com seu currículo.",
                "reevaluated after ": "O Kalicat vai comparar esta vaga de novo com seu currículo.",
                "resume failed: ":
                    "O currículo para esta vaga não ficou pronto. O Kalicat tenta de novo na próxima busca.",
            ], otherwise: "O Kalicat ainda vai comparar esta vaga com seu currículo.")
        case .queued:
            known([
                "requeued after: ": "Voltou para a fila. A versão do currículo feita para esta vaga já está pronta.",
                "applied despite the location doubt": "Combina com seu currículo. Há dúvida de local ou visto, "
                    + "mas suas regras mandam enviar mesmo assim.",
            ], otherwise: "Combina com seu currículo. A versão feita para esta vaga já está pronta.")
        case .reviewGeo:
            locationDoubt(details)
        case .gapPartial:
            lack(details, phrasing).map { "\($0) O resto combina." } ?? known([
                "confidence ": "A avaliação não teve certeza de que a vaga combina com seu currículo.",
            ], otherwise: "Pede algo que seu currículo não tem. O resto combina.")
        case .skippedTextareas:
            openQuestions ?? "O formulário tem perguntas abertas demais para o Kalicat responder sozinho."
        case .skippedLowConfidence:
            known([
                "school not chosen": "O formulário tem uma lista de faculdades, e a sua não está nela.",
                "\"": "O formulário pergunta \(Self.quote), e não há uma resposta pronta para isso.",
            ], otherwise: "O formulário faz uma pergunta que não tem resposta pronta.")
        case .skippedDomain:
            known([
                "no application link or e-mail": "A vaga não tem link nem e-mail para se candidatar.",
            ], otherwise: "A vaga recebe candidaturas num site que o Kalicat não preenche.")
        case .skippedCaptcha:
            known([
                "SMS": "O site pediu um código por SMS. O Kalicat não recebe SMS.",
                "identity verification": "O site pediu para confirmar quem você é. O Kalicat não faz isso por você.",
                "after submit: ": "O site pediu um captcha na hora de enviar. O Kalicat não resolve captcha.",
            ], otherwise: "O site pediu um captcha. O Kalicat não resolve captcha.")
        case .skippedLogin:
            "Só recebe candidatura de quem cria uma conta no site da empresa."
        case .skippedMedia:
            known([
                "hackerrank": "Pede um teste, e só você consegue fazer.",
                "testgorilla": "Pede um teste, e só você consegue fazer.",
                "codility": "Pede um teste, e só você consegue fazer.",
            ], otherwise: "Pede um vídeo em que você se apresenta.")
        case .skippedFormat:
            known([
                "brew install pandoc":
                    "O formulário só aceita currículo em Word. Com o pandoc instalado, o Kalicat cria esse arquivo.",
                "brew install poppler":
                    "O formulário só aceita currículo em Word. Com o poppler instalado, o Kalicat cria esse arquivo.",
                "Word": "O formulário só aceita currículo em Word, e o Kalicat não conseguiu criar esse arquivo.",
                "file upload": "O formulário pede o arquivo \(Self.quote), e o Kalicat só envia o currículo.",
            ], otherwise: "O formulário pede um arquivo que o Kalicat não tem.")
        case .failed where afterSubmit:
            "O site não confirmou o envio. A candidatura pode ter chegado."
        case .failed:
            known([
                "navigate: ": "O site não respondeu.",
                "no application form": "O Kalicat não achou o formulário na página.",
                "fill \"": "O Kalicat não conseguiu preencher \(Self.quote).",
                "validation errors: ": "O formulário não aceitou uma das respostas.",
                "security code": "O Kalicat não conseguiu usar o código que o site mandou por e-mail.",
                "smtp: ": "O e-mail da candidatura não saiu.",
                "direct e-mail application": "O e-mail da candidatura não saiu.",
                "browser": "O navegador do Kalicat não abriu.",
                "resume": "O currículo para esta vaga não ficou pronto.",
            ], otherwise: "Algo deu errado antes do fim.") + " A candidatura não chegou."
        case .rejected:
            lack(details, phrasing) ?? "A avaliação concluiu que a vaga não combina com seu currículo."
        case .skippedRules:
            brokenRule(details, phrasing) ?? known([
                "company: ": "Você pediu para não enviar currículo para esta empresa.",
                "freshness: ": "A vaga foi publicada há mais tempo do que suas regras aceitam.",
                "stale: ": "A vaga foi publicada há mais tempo do que suas regras aceitam.",
                "the title mentions none": "O título não fala de nenhuma das suas tecnologias.",
                "the title names": "O título fala de \(Self.quote), e suas regras recusam isso.",
                "stack: ": "A vaga não fala de nenhuma das suas tecnologias.",
                "no location information": "A vaga não diz se é remota nem onde fica.",
                "refuses sponsorship": "A empresa avisa que não ajuda com o visto.",
                "does not mention sponsorship": "A vaga não diz se a empresa ajuda com o visto.",
                "blocked term": "O texto diz \(Self.quote), e suas regras recusam isso.",
                "large_company_whitelist": "É remota, mas suas regras só aceitam algumas empresas nesse lugar.",
                "outside the allowed regions": "É remota, mas só para lugares fora das suas regras.",
                "no region or country is allowed": "É remota, e suas regras não aceitam nenhum lugar remoto.",
            ], otherwise: "A vaga não passou nas suas regras de busca.")
        case .skippedCooldown:
            "Seu currículo já foi para esta empresa. O Kalicat espera "
                + "\(Phrasing.count(cooldownDays, "dia", "dias")) para tentar de novo."
        case .skippedClosed:
            known([
                "not found": "A página da vaga não existe mais.",
                "no longer exists": "A página da vaga não existe mais.",
            ], otherwise: "A empresa parou de receber candidaturas.")
        }
    }

    public func missingSkills(_ details: JobDetails?) -> [String] {
        if let missing = details?.skills.missing, !missing.isEmpty {
            missing
        } else if let match = reason.firstMatch(of: /(?:\(missing |absent from master_cv\.yaml: )([^)]+)/) {
            match.1.split(separator: ", ").map(String.init)
        } else if let match = reason.firstMatch(of: /negative gate: the (?:title requires|requirements demand) (.+)/) {
            [String(match.1)]
        } else if let match = reason.firstMatch(of: /requires the (.+) certification/) {
            [String(match.1)]
        } else if let degree {
            [degree.capitalized]
        } else {
            []
        }
    }

    public func engineText(_ details: JobDetails?) -> String {
        switch section {
        case .needsDecision, .unfit: details.map(\.summary).flatMap { $0.isEmpty ? nil : $0 } ?? reason
        default: reason
        }
    }

    private func known(_ sentences: KeyValuePairs<String, String>, otherwise: String) -> String {
        guard let sentence = sentences.first(where: { reason.contains($0.key) })?.value else { return otherwise }
        guard sentence.contains(Self.quote) else { return sentence }
        return quoted.map { sentence.replacing(Self.quote, with: "“\($0)”") } ?? otherwise
    }

    private var quoted: String? {
        guard let quoted = reason.firstMatch(of: /"(?:[^"\\]|\\.)*"/)?.output else { return nil }
        let text = (try? JSONDecoder().decode(String.self, from: Data(quoted.utf8)))
            ?? String(quoted.dropFirst().dropLast())
        let words = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " *:✱"))
        guard !words.isEmpty else { return nil }
        return words.count > Self.longestQuote ? words.prefix(Self.longestQuote) + "…" : words
    }

    private var degree: String? {
        reason.firstMatch(of: /requires a (bachelor's|master's|doctorate) degree/).map { match in
            switch match.1 {
            case "bachelor's": "graduação"
            case "master's": "mestrado"
            default: "doutorado"
            }
        }
    }

    private func locationDoubt(_ details: JobDetails?) -> String {
        switch workplace(details) {
        case .remote: "A vaga é remota, mas o texto não deixa claro se aceita quem mora no seu país."
        case .hybrid: "A vaga é híbrida, e o texto não deixa claro se você pode trabalhar nesse lugar."
        case .onsite: "A vaga é presencial, e o texto não deixa claro se você pode trabalhar nesse lugar."
        case .unknown: "Combina com seu currículo, mas o texto não deixa claro se você pode trabalhar de onde mora."
        }
    }

    private func lack(_ details: JobDetails?, _ phrasing: Phrasing) -> String? {
        let names = missingSkills(details)
        guard !names.isEmpty else { return nil }
        let subject = reason.hasPrefix("negative gate: the title") ? "O título pede" : "Pede"
        let lacked = if let degree {
            degree
        } else if reason.contains(" certification, ") {
            "a certificação \(names[0])"
        } else {
            phrasing.list(names)
        }
        guard names.allSatisfy({ $0.count <= Self.longestName }) else { return "Pede o que seu currículo não tem." }
        return "\(subject) \(lacked), e seu currículo não tem."
    }

    private var openQuestions: String? {
        guard
            let match = reason.firstMatch(of: /(\d+) required free-text \w+ \(max (\d+)\)/),
            let count = Int(match.1), let most = Int(match.2)
        else { return nil }
        let limit = most == 0 ? "não há nenhuma" : most == 1 ? "é só 1" : "são \(most) ou menos"
        return "O formulário tem \(Phrasing.count(count, "pergunta aberta", "perguntas abertas")). "
            + "O Kalicat só envia quando \(limit)."
    }

    private func brokenRule(_ details: JobDetails?, _ phrasing: Phrasing) -> String? {
        if reason.hasPrefix("negative gate: ") {
            return lack(details, phrasing)
        }
        if let match = reason.firstMatch(of: /onsite: (.+) is not an allowed city/) {
            let kind = workplace(details) == .hybrid ? "híbrida" : "presencial"
            guard match.1 != "unknown location" else { return "É \(kind) e não diz em que cidade." }
            let cities = PlaceNames.inPortuguese(match.1.split(separator: " / ").map(String.init))
            return "É \(kind) em \(phrasing.list(cities)), e suas regras não aceitam esse lugar."
        }
        if let match = reason.firstMatch(of: /salary: (\w+) (\d+)\/year is below the .+ floor of (\d+)\/year/),
           let paid = Double(match.2), let least = Double(match.3) {
            let monthly = { phrasing.money($0 / 12, String(match.1)) }
            return "Paga até \(monthly(paid)) por mês. Seu mínimo é \(monthly(least))."
        }
        if let match = reason.firstMatch(of: /language "(\w+)"/),
           let language = phrasing.locale.localizedString(forLanguageCode: String(match.1)) {
            return "A vaga está em \(language), e suas regras não aceitam esse idioma."
        }
        return nil
    }
}
