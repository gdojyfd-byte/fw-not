"""FW Notes accepts only the panel's main-area planning and correction messages."""

import json
import re
from dataclasses import dataclass
from datetime import datetime

OWNER = "gdojyfd-byte"
REPO = OWNER + "/fw-not"
ROLES = ("planlayici", "uygulayici", "denetci", "raporlayici")
PLAN = "@claude Yalnız plan hazırla. Kod yazma. Yorum metnine PLAN: ile başla ve onay bekle."
REVISE = "@claude Planı şöyle düzelt: "
ANSWER = REVISE + "Önceki sorunun cevabı: "
APPROVE = "@claude Plan onaylandı, uygula.\n\n## Onaylanan plan\n"
REPLY = "\n\n## Claude’un sorusuna cevap\n"
AREA = '<!-- fallweiss-alan {"alan":"ana","dal":"main"} -->'
SIZES = {
    "küçük": ("sonnet low", "sonnet medium", "sonnet low", "haiku low"),
    "orta": ("opus high", "opus high", "sonnet medium", "haiku low"),
    "büyük": ("opus xhigh", "opus xhigh", "opus high", "sonnet low"),
}
FINISHED = "**Claude finished**\n\n---\n"
PEN = "Kalem hissi ve gecikme tablette denenmeli"


def require(condition):
    if not condition:
        raise ValueError("İş, kaynak veya panel biçimi doğrulanamadı.")


def plain(text, limit=2000):
    require(0 < len(text) <= limit and text.strip())
    require(all(c.isprintable() or c in "\n\t" for c in text))
    require(not re.search(r"<!--\s*fallweiss|\x60{3}fallweiss|@claude", text, re.I))
    return text


def block(name, data):
    raw = json.dumps(data, separators=(",", ":"), ensure_ascii=False)
    return f"<!-- fallweiss-{name} {raw} -->"


@dataclass(frozen=True)
class Task:
    number: int
    branch: str
    settings: dict
    template: str
    size: str
    request: str
    mode: str = "plan"
    head: str = ""

    def footer(self, mode):
        area = "\n\n" + AREA
        if mode == "pr-düzelt" and self.size != "özel":
            return area
        options = {"mod": mode, "şablon": self.template, "büyüklük": self.size}
        return area + "\n\n" + block("mod", options) + "\n\n" + block("ajanlar", self.settings)


def owner(row):
    return row["user"]["login"] == OWNER and row["user"]["type"] == "User"


def initial(issue):
    require(owner(issue) and "pull_request" not in issue and issue["state"] == "open")
    body = issue["body"].replace("\r\n", "\n")
    options, agents = body.rsplit("\n\n", 2)[-2:]
    mode = json.loads(options.removeprefix("<!-- fallweiss-mod ").removesuffix(" -->"))
    settings = json.loads(agents.removeprefix("<!-- fallweiss-ajanlar ").removesuffix(" -->"))
    template, size = mode["şablon"], mode["büyüklük"]
    require(template in ("görünüş", "özellik", "hata") and size in (*SIZES, "özel"))
    require(set(settings) == set(ROLES))
    for i, role in enumerate(ROLES):
        choice = settings[role]
        require(set(choice) == {"model", "efor"})
        require(choice["model"] in ("opus", "sonnet", "haiku", "fable"))
        require(choice["efor"] in ("low", "medium", "high", "xhigh", "max"))
        require(size == "özel" or " ".join((choice["model"], choice["efor"])) == SIZES[size][i])
    date = datetime.strptime(issue["created_at"], "%Y-%m-%dT%H:%M:%SZ")
    branch = f"claude/issue-{issue['number']}-{date:%Y%m%d-%H%M%S}"
    request, sep, _ = body.partition("\n\n" + PLAN)
    task = Task(issue["number"], branch, settings, template, size, plain(request, 32000))
    require(request.startswith("## Nihai hedef\n" + issue["title"] + "\n\n## Ayrıntılar\n"))
    require("\n\n## Bitince görmek istediklerim\n" in request and "\n\n## Dokunulmayacaklar\n" in request)
    # Exact reconstruction also rejects extra markers and duplicate JSON fields.
    require(sep and body == request + sep + task.footer("plan"))
    return task


def command(body, task, mode):
    footer = task.footer(mode)
    require(body.endswith(footer))
    return body[:-len(footer)]


def followup(task, body, last, approved):
    mode = "uygula" if body.startswith(APPROVE) else "plan"
    text = command(body, task, mode)
    previous = last["body"]
    if mode == "plan" and not text.startswith(ANSWER):
        require(not approved and text.startswith(REVISE) and previous.startswith("PLAN:"))
        return mode, previous + "\nDüzeltme: " + plain(text[len(REVISE):])
    if mode == "uygula":
        plan, marker, rest = text[len(APPROVE):].partition("\n\n<!-- fallweiss-cevap ")
        require(re.match(r"1[.)] +\S", plain(plan)))
        if not marker:
            require(not approved and previous == "PLAN:\n" + plan)
            return mode, plan
        require(plan == approved)
        prefix = str(last["id"]) + " -->" + REPLY
        require(rest.startswith(prefix))
        reply = rest[len(prefix):]
    else:
        suffix = f"\n\n<!-- fallweiss-cevap {last['id']} -->"
        require(not approved and text.endswith(suffix))
        reply = text[len(ANSWER):-len(suffix)]
    plain(reply)
    if reply.startswith("Kaldığın yerden devam et."):
        resume = f"Kaldığın yerden devam et. Önceki oturumun yorum numarası {last['id']}."
        require(reply == resume or approved and reply == resume + " Korunan iş dalı: " + task.branch)
        require(previous.startswith(FINISHED) and "takıldı" in previous)
    else:
        require(previous.startswith("SORU:"))
    return mode, approved + "\n" + previous + "\nYanıt: " + reply


def progress(role, *, stuck=False, report="", reason=""):
    rows = []
    for name in ROLES:
        if role == ROLES[0] and name != role:
            break
        state = "tamam" if report or ROLES.index(name) < ROLES.index(role) else "bekliyor"
        if name == role and not report:
            state = "takıldı" if stuck else "çalışıyor"
        note = " | " + plain(reason, 120) if name == role and stuck and reason else ""
        rows.append(f"{name} | {state}" + note)
    body = "```fallweiss-ilerleme\n" + "\n".join(rows) + "\n```"
    if report:
        require(len(report.encode()) <= 2400 and "```" not in plain(report, 2400))
        body += "\n\n```fallweiss-rapor\n" + report + "\n```"
    return FINISHED + body if stuck or report else body


def decision(text):
    kind, sep, value = text.partition(":")
    value = plain(value.strip())
    require(sep and "```" not in value)
    if kind == "PLAN":
        require(re.match(r"1[.)] +\S", value))
    else:
        require(kind == "SORU" and value.endswith("?") and value.count("?") == 1)
    return kind + ":\n" + value
