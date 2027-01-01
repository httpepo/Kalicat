import Foundation
@testable import KalicoCore
import Testing

func jobDetails(_ changes: [String: Any] = [:], matched: [String] = [], missing: [String] = []) throws -> JobDetails {
    let details: [String: Any] = [
        "schema": 1, "id": 1, "workplace": "", "locations": [String](), "salary": NSNull(), "description": "",
        "skills": ["matched": matched, "missing": missing], "summary": "",
    ]
    return try .decode(JSONSerialization.data(withJSONObject: details.merging(changes) { _, new in new }))
}

struct JobReasonTests {
    private func found(_ status: String, _ reason: String, locations: [String] = []) throws -> FoundJob {
        let job = foundJob(1, "Vela Robotics", [
            "status": status, "reason": reason, "locations": locations,
            "after_submit": reason.hasPrefix("unconfirmed after submit: "),
        ])
        return try #require(JobsReport.decode(jobsData([job])).jobs.first)
    }

    private func sentence(_ status: String, _ reason: String, _ details: JobDetails? = nil) throws -> String {
        try found(status, reason).explanation(details, cooldownDays: 120, phrasing())
    }

    @Test(arguments: [
        ("NEW", "", "O Kalicat ainda vai comparar esta vaga com seu currículo."),
        ("NEW", "requeued after: negative gate: the title requires Kotlin",
         "O Kalicat vai comparar esta vaga de novo com seu currículo."),
        ("NEW", "reevaluated after master_cv.yaml changed; was: coverage 58% < 75% (missing Kotlin); tversky 0.52",
         "O Kalicat vai comparar esta vaga de novo com seu currículo."),
        ("NEW", "resume failed: typst: exit status 1",
         "O currículo para esta vaga não ficou pronto. O Kalicat tenta de novo na próxima busca."),
        ("QUEUED", "meets essentially all must-haves",
         "Combina com seu currículo. A versão feita para esta vaga já está pronta."),
        ("QUEUED", "requeued after: Asks for three years of Kotlin",
         "Voltou para a fila. A versão do currículo feita para esta vaga já está pronta."),
        ("QUEUED", "applied despite the location doubt, hoping for visa sponsorship: geographic concern",
         "Combina com seu currículo. Há dúvida de local ou visto, mas suas regras mandam enviar mesmo assim."),
        ("SKIPPED_TEXTAREAS", "3 required free-text questions (max 2)",
         "O formulário tem 3 perguntas abertas. O Kalicat só envia quando são 2 ou menos."),
        ("SKIPPED_TEXTAREAS", "2 required free-text answers (max 1)",
         "O formulário tem 2 perguntas abertas. O Kalicat só envia quando é só 1."),
        ("SKIPPED_TEXTAREAS", "1 required free-text questions (max 0)",
         "O formulário tem 1 pergunta aberta. O Kalicat só envia quando não há nenhuma."),
        ("SKIPPED_DOMAIN",
         "no automatic application channel: domain outside the whitelist (https://jobs.example.com/1)",
         "A vaga recebe candidaturas num site que o Kalicat não preenche."),
        ("SKIPPED_DOMAIN", "no automatic application channel: no application link or e-mail",
         "A vaga não tem link nem e-mail para se candidatar."),
        ("SKIPPED_CAPTCHA", "after submit: hCaptcha",
         "O site pediu um captcha na hora de enviar. O Kalicat não resolve captcha."),
        ("SKIPPED_CAPTCHA", "Cloudflare Turnstile did not pass",
         "O site pediu um captcha. O Kalicat não resolve captcha."),
        ("SKIPPED_CAPTCHA", "SMS/phone verification (sms code)",
         "O site pediu um código por SMS. O Kalicat não recebe SMS."),
        ("SKIPPED_CAPTCHA", "identity verification (CLEAR)",
         "O site pediu para confirmar quem você é. O Kalicat não faz isso por você."),
        ("SKIPPED_LOGIN", "the form asks for a password (account wall)",
         "Só recebe candidatura de quem cria uma conta no site da empresa."),
        ("SKIPPED_MEDIA", "requires video introduction", "Pede um vídeo em que você se apresenta."),
        ("SKIPPED_MEDIA", "requires hackerrank", "Pede um teste, e só você consegue fazer."),
        ("SKIPPED_FORMAT", "the form only accepts Word resumes (pandoc missing: brew install pandoc)",
         "O formulário só aceita currículo em Word. Com o pandoc instalado, o Kalicat cria esse arquivo."),
        ("SKIPPED_FORMAT", "the form only accepts Word resumes: pandoc: exit status 1",
         "O formulário só aceita currículo em Word, e o Kalicat não conseguiu criar esse arquivo."),
        ("SKIPPED_FORMAT", #"required file upload "Portfolio *": only the resume is uploaded automatically"#,
         "O formulário pede o arquivo “Portfolio”, e o Kalicat só envia o currículo."),
        ("SKIPPED_COOLDOWN", "applied to Vela Robotics on 2026-11-20 (cooldown 120 days)",
         "Seu currículo já foi para esta empresa. O Kalicat espera 120 dias para tentar de novo."),
        ("SKIPPED_CLOSED", "no longer accepting applications", "A empresa parou de receber candidaturas."),
        ("SKIPPED_CLOSED", "page not found", "A página da vaga não existe mais."),
        ("SKIPPED_CLOSED", "the Greenhouse job no longer exists", "A página da vaga não existe mais."),
    ])
    func theEngineIsExplainedInPortuguese(_ status: String, _ reason: String, _ expected: String) throws {
        #expect(try sentence(status, reason) == expected)
    }

    @Test(arguments: [
        ("fill \"School\": no option matches", "O Kalicat não conseguiu preencher “School”. A candidatura não chegou."),
        ("navigate: context deadline exceeded", "O site não respondeu. A candidatura não chegou."),
        ("no application form found on the page",
         "O Kalicat não achou o formulário na página. A candidatura não chegou."),
        ("validation errors: [\"Email is required\"]",
         "O formulário não aceitou uma das respostas. A candidatura não chegou."),
        ("security code: no message in 120s",
         "O Kalicat não conseguiu usar o código que o site mandou por e-mail. A candidatura não chegou."),
        ("browser: Chrome not found", "O navegador do Kalicat não abriu. A candidatura não chegou."),
        ("resume file missing: data/resumes/7.pdf",
         "O currículo para esta vaga não ficou pronto. A candidatura não chegou."),
        ("something the app has never seen", "Algo deu errado antes do fim. A candidatura não chegou."),
        ("unconfirmed after submit: no confirmation after submit",
         "O site não confirmou o envio. A candidatura pode ter chegado."),
    ])
    func aFailureSaysWhetherTheApplicationArrived(_ reason: String, _ expected: String) throws {
        #expect(try sentence("FAILED", reason) == expected)
    }

    @Test(arguments: [
        (#""Notice period*" answered with confidence 0.55 (< 0.80)"#, "Notice period"),
        (#""Which \"side\" app\nare you proud of? *": no option matches the saved answer"#,
         #"Which "side" app are you proud of?"#),
        (#"model answer for "Onde você mora?" fits no option: no option matches"#, "Onde você mora?"),
        (#""Expected salary": the salary answer "72,000+ per year" fits no option"#, "Expected salary"),
    ])
    func theQuestionWithoutAnAnswerIsQuoted(_ reason: String, _ question: String) throws {
        #expect(try sentence("SKIPPED_LOW_CONFIDENCE", reason)
            == "O formulário pergunta “\(question)”, e não há uma resposta pronta para isso.")
    }

    @Test func aQuestionThatIsMissingOrTooLongDoesNotBreakTheSentence() throws {
        let long = String(repeating: "Tell us more. ", count: 40)
        let cut = try sentence("SKIPPED_LOW_CONFIDENCE", "\"\(long)\" answered with confidence 0.10 (< 0.80)")

        #expect(cut.hasPrefix("O formulário pergunta “Tell us more. Tell us more."))
        #expect(cut.hasSuffix("…”, e não há uma resposta pronta para isso."))
        #expect(cut.count < 200)
        #expect(try sentence("SKIPPED_LOW_CONFIDENCE", #""" answered with confidence 0.00 (< 0.80)"#)
            == "O formulário faz uma pergunta que não tem resposta pronta.")
        #expect(try sentence("SKIPPED_LOW_CONFIDENCE", "unknown required fields and no model answer: timeout")
            == "O formulário faz uma pergunta que não tem resposta pronta.")
    }

    @Test func aGapNamesWhatIsMissingAndSaysThatTheRestFits() throws {
        let reason = "Asks for three years of Kotlin"

        #expect(try sentence("GAP_PARTIAL", reason) == "Pede algo que seu currículo não tem. O resto combina.")
        #expect(try sentence("GAP_PARTIAL", reason, jobDetails(missing: ["Kotlin"]))
            == "Pede Kotlin, e seu currículo não tem. O resto combina.")
        #expect(try sentence("GAP_PARTIAL", reason, jobDetails(missing: ["Kotlin", "GraphQL"]))
            == "Pede Kotlin e GraphQL, e seu currículo não tem. O resto combina.")
        #expect(try sentence("GAP_PARTIAL", reason, jobDetails(missing: [
            "Five years of experience leading a team of mobile engineers",
        ])) == "Pede o que seu currículo não tem. O resto combina.")
        #expect(try sentence("GAP_PARTIAL", "confidence 0.55 below 0.70")
            == "A avaliação não teve certeza de que a vaga combina com seu currículo.")
        #expect(try sentence("GAP_PARTIAL", "cited skills absent from master_cv.yaml: Metal, ARKit")
            == "Pede Metal e ARKit, e seu currículo não tem. O resto combina.")
    }

    @Test(arguments: [
        ("coverage 58% < 75% (missing Kotlin, GraphQL); tversky 0.52", ["Kotlin", "GraphQL"],
         "Pede Kotlin e GraphQL, e seu currículo não tem."),
        ("negative gate: the title requires React Native", ["React Native"],
         "O título pede React Native, e seu currículo não tem."),
        ("negative gate: the requirements demand Flutter", ["Flutter"], "Pede Flutter, e seu currículo não tem."),
        ("requirement: the job requires a master's degree; master_cv.yaml's highest is bachelor's", ["Mestrado"],
         "Pede mestrado, e seu currículo não tem."),
        ("requirement: the job requires the CISSP certification, which is not in master_cv.yaml", ["CISSP"],
         "Pede a certificação CISSP, e seu currículo não tem."),
        ("Backend role, not mobile", [], "A avaliação concluiu que a vaga não combina com seu currículo."),
    ])
    func aRefusalByTheResumeNamesWhatIsMissing(_ reason: String, _ missing: [String], _ expected: String) throws {
        let job = try found("REJECTED", reason)

        #expect(job.missingSkills(nil) == missing)
        #expect(job.explanation(nil, cooldownDays: 120, try phrasing()) == expected)
    }

    @Test func whatTheEngineReadsInThePostingWinsOverTheReason() throws {
        let job = try found("REJECTED", "coverage 58% < 75% (missing Kotlin); tversky 0.52")

        #expect(try job.missingSkills(jobDetails(missing: ["Kotlin", "Android"])) == ["Kotlin", "Android"])
        #expect(try job.missingSkills(jobDetails()) == ["Kotlin"])
    }

    @Test func aLocationDoubtSaysHowTheJobIsDone() throws {
        let reason = "geographic concern"
        let remote = "A vaga é remota, mas o texto não deixa claro se aceita quem mora no seu país."

        #expect(try sentence("REVIEW_GEO", reason, jobDetails(["workplace": "remote"])) == remote)
        #expect(try found("REVIEW_GEO", reason, locations: ["Remote, US"])
            .explanation(nil, cooldownDays: 120, phrasing()) == remote)
        #expect(try sentence("REVIEW_GEO", reason, jobDetails(["workplace": "hybrid"]))
            == "A vaga é híbrida, e o texto não deixa claro se você pode trabalhar nesse lugar.")
        #expect(try sentence("REVIEW_GEO", reason, jobDetails(["workplace": "onsite"]))
            == "A vaga é presencial, e o texto não deixa claro se você pode trabalhar nesse lugar.")
        #expect(try sentence("REVIEW_GEO", reason)
            == "Combina com seu currículo, mas o texto não deixa claro se você pode trabalhar de onde mora.")
    }

    @Test(arguments: [
        ("onsite: Austin is not an allowed city", "É presencial em Austin, e suas regras não aceitam esse lugar."),
        ("onsite: Berlin, Germany / Lisbon is not an allowed city",
         "É presencial em Berlin, Alemanha e Lisbon, e suas regras não aceitam esse lugar."),
        ("onsite: unknown location is not an allowed city", "É presencial e não diz em que cidade."),
        ("salary: BRL 84000/year is below the remote:Brazil floor of 156000/year",
         "Paga até R$ 7 mil por mês. Seu mínimo é R$ 13 mil."),
        ("remote:Europe: language \"de\" not in [en]", "A vaga está em alemão, e suas regras não aceitam esse idioma."),
        ("remote:United States: blocked term \"US Citizen Only\"",
         "O texto diz “US Citizen Only”, e suas regras recusam isso."),
        ("remote:Brazil: Vela is not in large_company_whitelist",
         "É remota, mas suas regras só aceitam algumas empresas nesse lugar."),
        ("remote: DE is outside the allowed regions", "É remota, mas só para lugares fora das suas regras."),
        ("remote: no region or country is allowed", "É remota, e suas regras não aceitam nenhum lugar remoto."),
        ("stack: the title names \"Android\"", "O título fala de “Android”, e suas regras recusam isso."),
        ("stack: the title mentions none of iOS, Swift", "O título não fala de nenhuma das suas tecnologias."),
        ("company: \"Vela\" is in excluded_companies", "Você pediu para não enviar currículo para esta empresa."),
        ("stale: posted 60h ago (> 48h)", "A vaga foi publicada há mais tempo do que suas regras aceitam."),
        ("negative gate: the title requires Flutter", "O título pede Flutter, e seu currículo não tem."),
        ("a rule from the future", "A vaga não passou nas suas regras de busca."),
    ])
    func aBrokenRuleIsNamed(_ reason: String, _ expected: String) throws {
        #expect(try sentence("SKIPPED_RULES", reason).replacing("\u{A0}", with: " ") == expected)
    }

    @Test func aBrokenRuleComesBeforeWhatTheResumeLacks() throws {
        #expect(try sentence("SKIPPED_RULES", "remote: US is outside the allowed regions", jobDetails(missing: ["GraphQL"]))
            == "É remota, mas só para lugares fora das suas regras.")
    }

    @Test func aHybridJobOutsideTheRulesIsNotCalledOnSite() throws {
        let reason = "onsite: São Paulo, Brazil is not an allowed city"

        #expect(try sentence("SKIPPED_RULES", reason, jobDetails(["workplace": "hybrid"]))
            == "É híbrida em São Paulo, Brasil, e suas regras não aceitam esse lugar.")
    }

    @Test func everyRuleOfTheEngineHasItsOwnSentence() throws {
        let file = Golden.repository.appending(path: "internal/rules/rules.go")
        let source = try String(contentsOf: file, encoding: .utf8)
        let places = /"((?:stack|company|salary|freshness|workplace|onsite|visa|remote|%s): (?:[^"\\]|\\.)*)"/
        let reasons = source.matches(of: places).map { match in
            [("%q", "\"de\""), ("%.0f", "60000"), ("%g", "48"), ("%v", "[en]"), ("%s", "USD")]
                .reduce(String(match.1)) { $0.replacing($1.0, with: $1.1) }
        }

        #expect(reasons.count == 21)
        for reason in reasons {
            #expect(try sentence("SKIPPED_RULES", reason) != "A vaga não passou nas suas regras de busca.", "\(reason)")
        }
    }

    @Test func everyJobOfTheEngineIsExplained() throws {
        for job in try JobsReport.decode(Golden.data("jobs")).jobs {
            let text = try job.explanation(nil, cooldownDays: 120, phrasing())

            #expect(text.hasSuffix("."), "\(text)")
            #expect(text != job.why)
        }
    }

    @Test func theEngineTextIsTheOneWithTheDetail() throws {
        let summary = ["summary": "Remote, but only in US time zones"]

        #expect(try found("REVIEW_GEO", "geographic concern").engineText(jobDetails(summary)) == summary["summary"])
        #expect(try found("REVIEW_GEO", "geographic concern").engineText(jobDetails()) == "geographic concern")
        #expect(try found("REVIEW_GEO", "geographic concern").engineText(nil) == "geographic concern")
        #expect(try found("SKIPPED_CAPTCHA", "hCaptcha").engineText(jobDetails(summary)) == "hCaptcha")
    }
}
