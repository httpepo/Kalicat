extension ResumeModel {
    public var problemsTitle: String {
        Phrasing.count(problems.count, "problema no currículo", "problemas no currículo")
    }

    public var problemsAdvice: String {
        refusal == nil
            ? "O Kalico não envia nada até você corrigir e salvar."
            : "Nada foi salvo. Corrija e salve de novo."
    }

    public static func savedText(isOn: Bool) -> String {
        isOn
            ? "Currículo salvo. O Kalico reinicia sozinho em alguns minutos para usar a versão nova e, na próxima "
                + "busca, avalia de novo as vagas recusadas por falta de habilidades."
            : "Currículo salvo. Na próxima busca, o Kalico avalia de novo as vagas recusadas por falta de habilidades."
    }
}
