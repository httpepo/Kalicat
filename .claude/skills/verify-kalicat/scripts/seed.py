import datetime
import json
import shutil
import sqlite3
import time

MODEL = "gemma-4-12B-it-oQ4e-mtp"
OTHER_MODEL = "Qwen3-14B-4bit"
MODEL_KEY = "test-key"
MAIL_PASSWORD = "test-password"

MINUTE, HOUR, DAY = 60, 3600, 86400
PAST_THE_HOUR = 5 * MINUTE

RESUME = """\
# An invented resume. This comment must survive every save of the app.
personal:
  first_name: "Ana"
  last_name: "Prado"
  headline: "Senior iOS Engineer"
  email: "ana@example.org"
  phone: "+55 81 90000-0000"
  location: "Recife, PE, Brazil"
  city: "Recife"
  region: "PE"
  country: "Brazil"
  years_of_experience: 8
  links:
    github: ""
    linkedin: "https://www.linkedin.com/in/example"
    portfolio: ""

summary: >-
  iOS engineer with 8 years building Swift and SwiftUI apps, from the first sketch
  to the App Store. Likes small teams and apps that open fast.

titles:
  - "Senior iOS Engineer"
  - "iOS Engineer"

skills:
  - name: "Swift"
    years: 8
  - name: "SwiftUI"
    years: 5
  - name: "UIKit"
    years: 8
  - name: "Core Data"
    years: 6
  - name: "StoreKit"
    years: 2
  - name: "XCTest"
    years: 6

experience:
  - company: "Estúdio Farol"
    title: "Senior iOS Engineer"
    location: "Remote"
    start: "Jan 2022"
    end: "Present"
    bullets:
      - text: "Rebuilt the checkout in SwiftUI and shipped it in small steps."
        skills: ["Swift", "SwiftUI"]
      - "Helped two junior engineers release their first features."
  - company: "Maré Apps"
    title: "iOS Engineer"
    location: "Recife"
    start: "Mar 2019"
    end: "Dec 2021"
    bullets:
      - "Built the offline mode of a delivery app used where the signal is weak."

projects:
  - name: "Caderneta"
    role: "Developer"
    platforms: ["iOS"]
    summary: "A small notebook for shared house expenses."
    skills: ["Core Data"]

education:
  - institution: "Universidade do Litoral"
    degree: "BSc in Computer Science"
    start: "2013"
    end: "2017"

awards:
  - "Best accessibility project, local developer meetup, 2023"

volunteering:
  - role: "Mentor"
    organization: "Clube de Código"
    start: "2021"

languages:
  - name: "Portuguese"
    level: "Native"
  - name: "English"
    level: "Fluent"

certifications: []
"""

ANSWERS = """\
answers:
  - patterns: ["years of experience"]
    answer: "8"
  - patterns: ["willing to relocate"]
    answer: "Yes"
"""

SETTINGS = """\
# Invented settings. This comment must survive every change of the app.
llm:
  base_url: "http://127.0.0.1:{port}"
  chat_model: "{model}"   # the recommended one

mail:
  address: "ana.jobs@example.org"
  imap_host: "127.0.0.1"
  imap_port: 1993
  smtp_host: "127.0.0.1"
  smtp_port: 1587
  password_command: "security find-generic-password -s job-engine-mail -w"

application:
  max_per_day: 20
  min_interval_minutes: 20
  max_interval_minutes: 40
"""

POSTING = """\
You will own payments in our iOS app, from the cart to the receipt. We write Swift and SwiftUI and release every two weeks.

Your first project is a new checkout for people who pay with a weak signal and one free hand. You will plan it with design, ship it in small steps and watch how people use it.

We work remotely across the world and meet in person twice a year."""

GOOD, GAP, PLACE, BAD = "ALTA_ADERENCIA", "GAP_PARCIAL", "REVISAO_MANUAL_GEO", "REJEITADA"

JOBS = [
    ("Opal Dental", "Senior iOS Engineer", "REVIEW_GEO", 3 * HOUR, PLACE,
     "The posting does not say whether it hires in Brazil", "$150k - $180k", []),
    ("Kite Freight", "iOS Engineer, Payments", "GAP_PARTIAL", 8 * HOUR, GAP,
     "Asks for GraphQL, which the resume does not have", "US$ 130,000 - US$ 160,000 per year", ["GraphQL"]),
    ("Cobalto", "Mobile Engineer", "SKIPPED_TEXTAREAS", 1 * DAY, GOOD, "3 required open questions", "", []),
    ("Ventania", "iOS Engineer", "SKIPPED_DOMAIN", 2 * DAY, GOOD, "no e-mail and no known form", "", []),
    ("Basalto", "iOS Engineer", "QUEUED", 1 * HOUR, GOOD, "", "", []),
    ("Nimbus Health", "Mobile Engineer", "QUEUED", 2 * HOUR, GOOD, "", "", []),
    ("Garoa Labs", "iOS Engineer", "NEW", 22 * MINUTE, "", "", "", []),
    ("Harbor Lane", "iOS Engineer", "FAILED", 6 * HOUR, GOOD, "submit: the page did not answer in 60 s", "", []),
    ("Coral Bank", "Senior iOS Engineer", "FAILED", 9 * HOUR, GOOD,
     "unconfirmed after submit: no confirmation page in 30 s", "", []),
    ("Pico Frame", "Senior Mobile Engineer", "REJECTED", 1 * DAY, BAD,
     "must-have coverage 60%: missing GraphQL", "", ["GraphQL"]),
    ("Tatu Games", "Mobile Engineer", "REJECTED", 2 * DAY, BAD,
     "must-have coverage 40%: missing Unity, C#", "", ["Unity", "C#"]),
    ("Rio Doce", "iOS Engineer", "SKIPPED_RULES", 1 * DAY, "", "salary: USD 60000 is below the floor", "$60k", []),
    ("Cacto", "iOS Engineer", "SKIPPED_COOLDOWN", 2 * DAY, "", "applied 40 days ago", "", []),
    ("Papel Kraft", "iOS Engineer", "SKIPPED_CLOSED", 3 * DAY, "", "the posting is closed", "", []),
]

APPLICATIONS = [
    ("Vela Robotics", "Senior iOS Engineer", "greenhouse", 12 * MINUTE, {}),
    ("Norte Pagamentos", "Desenvolvedor iOS", "email", 3 * HOUR, {}),
    ("Atlas Grocery", "iOS Engineer", "greenhouse", 2 * DAY, {"confirmed": True}),
    ("Tern Weather", "Senior iOS Engineer", "ashby", 5 * DAY, {"confirmed": True}),
    ("Lumen Bank", "Senior iOS Engineer", "greenhouse", 9 * DAY, {
        "confirmed": True, "note": "Conversa na terça, às 15h.",
        "reply": ("interview", "Next steps", "talent@lumenbank.example", 2 * HOUR)}),
    ("Meridian Rail", "iOS Engineer", "manual", 12 * DAY, {
        "reply": ("interview", "Let us talk", "jobs@meridianrail.example", 2 * DAY)}),
    ("Paper Crane", "Senior iOS Engineer", "ashby", 24 * DAY, {
        "confirmed": True, "reply": ("offer", "Your offer", "people@papercrane.example", 1 * HOUR)}),
    ("Saguaro", "Mobile Engineer", "greenhouse", 20 * DAY, {
        "confirmed": True, "reply": ("rejection", "Your application", "no-reply@saguaro.example", 4 * DAY)}),
    ("Juniper Fit", "iOS Engineer", "lever", 35 * DAY, {"confirmed": True}),
]


def write_examples(folder, repo):
    (folder / "config/templates").mkdir(parents=True)
    (folder / "data").mkdir()
    for example in (repo / "config").glob("*.example.yaml"):
        shutil.copy(example, folder / "config")
    shutil.copy(repo / "config/templates/ats_resume.typ", folder / "config/templates")


def write_config(folder, repo, port):
    write_examples(folder, repo)
    (folder / "config/master_cv.yaml").write_text(RESUME)
    (folder / "config/qa_memory.yaml").write_text(ANSWERS)
    (folder / "config/engine.yaml").write_text(SETTINGS.format(port=port, model=MODEL))
    shutil.copy(repo / "config/profile_rules.example.yaml", folder / "config/profile_rules.yaml")


def write_history(folder):
    now = int(time.time())
    database = sqlite3.connect(folder / "data/jobs.db")
    with database:
        for job in JOBS:
            company, title, status, age, verdict, reason, salary, missing = job
            add_job(database, now, company, title, status, age, source="greenhouse", verdict=verdict,
                    reason=reason, salary=salary, missing=missing)
        for application in APPLICATIONS:
            add_application(database, folder, now, *application)
        for hours in range(3):
            for source, found in (("greenhouse", 4 - hours), ("ashby", 3 if hours == 0 else 0)):
                start = now - 18 * MINUTE - hours * HOUR
                insert(database, "source_runs", source=source, started_at=start, finished_at=start + 40,
                       fetched=120, inserted=found)
        cycle = {"StartedAt": moment(now - 18 * MINUTE), "FinishedAt": moment(now - 17 * MINUTE),
                 "NextAt": moment(now + 42 * MINUTE), "Error": ""}
        insert(database, "kv", key="cycle:last", value=json.dumps(cycle), updated_at=now)
        insert(database, "kv", key="apply:next", value=moment(now + 20 * MINUTE), updated_at=now)
    database.close()


def add_job(database, now, company, title, status, age, source, verdict="", reason="", salary="", missing=(),
            resume=""):
    key = key_of(company)
    seen = now - age - PAST_THE_HOUR
    audit = json.dumps({"category": verdict, "confidence": 0.9, "evidence_skills": ["Swift", "SwiftUI"],
                        "missing_skills": list(missing), "geo_concern": verdict == PLACE, "summary": reason,
                        "tversky": 0.7, "coverage": 0.8}) if verdict else ""
    link = f"https://{key}.example/jobs/1"
    return insert(database, "jobs", source=source, external_id=key, ats=source, company_slug=key, company=company,
                  company_key=key, title=title, location="Remote", workplace="remote", url=link,
                  apply_url=f"{link}/apply", description=POSTING, salary=salary, language="en",
                  region="remote:Worldwide", published_at=seen, first_seen_at=seen, last_seen_at=seen, status=status,
                  reason=reason, score=0.5, audit_category=verdict, audit_json=audit, resume_path=resume,
                  updated_at=seen)


def add_application(database, folder, now, company, title, channel, age, more):
    sent = now - age - PAST_THE_HOUR
    status = "CONFIRMED" if more.get("confirmed") else "SUBMITTED"
    resume = f"data/resumes/{key_of(company)}.pdf"
    if channel != "manual":
        (folder / resume).parent.mkdir(exist_ok=True)
        (folder / resume).write_bytes(b"%PDF-1.4\n")
    job = add_job(database, now, company, title, status, age + 2 * HOUR, source=channel, verdict=GOOD,
                  resume=resume if channel != "manual" else "")
    application = insert(database, "applications", job_id=job, channel=channel, status=status,
                         company_key=key_of(company), started_at=sent - 90, finished_at=sent,
                         confirmed_at=sent + HOUR if more.get("confirmed") else None, note=more.get("note", ""))
    if "reply" in more:
        kind, subject, sender, reply_age = more["reply"]
        insert(database, "replies", message_id=key_of(company), application_id=application, kind=kind,
               subject=subject, sender=sender, received_at=now - reply_age - PAST_THE_HOUR)


def insert(database, table, **values):
    names, marks = ", ".join(values), ", ".join("?" * len(values))
    return database.execute(f"INSERT INTO {table} ({names}) VALUES ({marks})", list(values.values())).lastrowid


def key_of(company):
    return "".join(letter for letter in company.lower() if letter.isalnum())


def moment(seconds):
    return datetime.datetime.fromtimestamp(seconds).astimezone().isoformat(timespec="seconds")
