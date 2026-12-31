extension ResumeModel {
    public var problemsTitle: String {
        Phrasing.count(problems.count, "problema no currículo", "problemas no currículo")
    }

    public var problemsAdvice: String {
        refusal == nil
            ? "O Kalicat não envia nada até você corrigir e salvar."
            : "Nada foi salvo. Corrija e salve de novo."
    }

    public static func savedText(isOn: Bool) -> String {
        isOn
            ? "Currículo salvo. O Kalicat reinicia sozinho em alguns minutos para usar a versão nova e, na próxima "
                + "busca, avalia de novo as vagas recusadas por falta de habilidades."
            : "Currículo salvo. Na próxima busca, o Kalicat avalia de novo as vagas recusadas por falta de habilidades."
    }

    public static func removedText(_ name: String) -> String {
        let words = name.count > longestName ? "\(name.prefix(longestName))…" : name
        return "Você removeu \(words)\(words.last.map(".…!?".contains) == true ? "" : ".")"
    }

    private static var longestName: Int { 60 }
}

extension Resume {
    public static func period(from start: String?, to end: String?) -> String? {
        switch (start, end) {
        case (nil, nil): nil
        case let (nil, end?): end
        case let (start?, end): "\(start) to \(end ?? "present")"
        }
    }
}

extension Resume.Skill {
    public var yearsPhrase: String? {
        years.map { "\(YearsText.text($0)) \($0 < 2 ? "ano" : "anos")" }
    }
}

extension EngineStatus.MissingSkill {
    public var jobsText: String {
        Phrasing.count(jobs, "vaga", "vagas")
    }
}
