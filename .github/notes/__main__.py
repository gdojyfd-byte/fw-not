import json
import os
import re
import signal
import sys
import tempfile
from pathlib import Path

from panel import api, app_token, validate, verify_sources
from protocol import OWNER, PEN, ROLES, decision, progress, require
from generate import UnexpectedImage
from safety import SecretFound, scan
from work import BlockedFile, Work


LIMITS = {
    "ANDROID": "Bu değişiklik Android'e özel bir düzenleme gerektiriyor. Ayrı bir çalışma gerekiyor.",
    "WINDOWS": "Bu değişiklik Windows'a özel bir düzenleme gerektiriyor. Ayrı bir çalışma gerekiyor.",
    "PAKET": "Bu değişiklik için uygulamaya yeni bir paket eklenmesi gerekiyor. Ayrı bir çalışma gerekiyor.",
}


class Stopped(Exception):
    """Only fixed, public explanations are passed to this exception."""


def visual_approval(review, images):
    seen = re.findall(r"^GÖRDÜM (\S+) \| (\S[^\n]*)$", review, re.M)
    if sorted(path for path, _ in seen) != sorted(images):
        raise UnexpectedImage


def execute(work, token, send):
    def publish(body):
        scan(body, token)
        send(body)

    def agent(role, extra=""):
        text = work.agent(role, extra)
        scan(text, token)
        return text

    if work.task.mode == "plan":
        publish(decision(agent("planlayici")))
        return
    feedback = ""
    for attempt in range(4):
        publish(progress("uygulayici"))
        selection = agent("uygulayici", feedback)
        if selection.startswith("SORU:"):
            publish(decision(selection))
            return
        if selection.startswith("SINIR: ") and selection[7:] in LIMITS:
            raise Stopped(LIMITS[selection[7:]])
        try:
            tests = work.stage(selection)
        except BlockedFile as error:
            feedback = ("İzin dışı değişiklik geri alındı. Şu dosyalara dokunmadan düzelt: " + str(error))
            if attempt == 3:
                raise Stopped("Değişiklik izin verilen dosyalarla tamamlanamadı. İsteğin kapsamı daraltılmalı.") from None
            continue
        images = vars(work).get("images", [])
        image_list = "\n".join(images)
        passed, output = work.test(tests)
        if not passed:
            feedback = "İlgili test başarısız. Düzelt.\n" + output
            continue
        # Keep ordinary checkpoints. Never publish a new baseline before visual review.
        if not images:
            work.push(token)
        publish(progress("denetci"))
        passed, output = work.test(tests)
        if not passed:
            feedback = "Denetim testi başarısız. Düzelt.\n" + output
            continue
        diff = work.index("diff", "--cached", "--no-ext-diff", work.base, "--", ":(exclude)metadata")
        evidence = "\nTestler: " + ", ".join(tests) + "\n" + output + "\nFark:\n" + diff[:80000]
        if images:
            evidence += "\nÖnce ve sonra görüntülerini karşılaştır. Yenilenenler:\n" + image_list
        review = agent("denetci", evidence)
        if review.startswith("DÜZELT:"):
            feedback = review
            continue
        require(review.startswith("UYGUN:"))
        if images:
            visual_approval(review, images)
            work.push(token)
        publish(progress("raporlayici"))
        appendix = "\nTüm testler PR'da çalışacak."
        if images:
            appendix += "\nYenilenen örnek ekran görüntüleri\n" + image_list
        for _ in range(2):
            report = agent("raporlayici", review + "\nGeçen testler: " + ", ".join(tests)
                           + f"\nEn çok {2300 - len(appendix.encode())} UTF-8 baytı yaz. Görsel listesini akış ekler.")
            if PEN not in report and re.search("kalem|stylus|stroke|onyxsdk_pen|s[ -]pen", work.task.request + review + diff, re.I):
                report += "\n" + PEN
            report += appendix
            if len(report.encode()) <= 2400 and re.search(r"İstenen 1 [✓✗]", report):
                require(work.remote() == work.head)
                publish(progress("raporlayici", report=report))
                return
        raise ValueError("Rapor biçimi doğrulanamadı.")
    raise Stopped("Tekrarlanan düzeltmelerden sonra ilgili testler veya denetim tamamlanamadı.")


def main():
    require(os.environ["GITHUB_ACTOR"] == os.environ["GITHUB_TRIGGERING_ACTOR"] == OWNER)
    require(os.environ["GITHUB_REF"] == "refs/heads/main")
    event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
    task = validate(event, os.environ["GITHUB_EVENT_NAME"])
    verify_sources(task, event)
    if sys.argv[1] == "validate":
        with open(os.environ["GITHUB_OUTPUT"], "a") as output:
            print("mode=" + task.mode, file=output)
        return
    require(task.mode == os.environ["EXPECTED_MODE"] and os.environ["CLAUDE_CODE_OAUTH_TOKEN"])
    token = app_token(task.mode != "plan")
    role = "planlayici" if task.mode == "plan" else "uygulayici"
    first = progress(role)
    scan(first, token)
    comment = api(f"issues/{event['issue']['number']}/comments", {"body": first}, token=token)
    require(comment["user"]["login"] == "claude[bot]")

    def publish(body):
        nonlocal role
        scan(body, token)
        for name in ROLES:
            if name + " | çalışıyor" in body:
                role = name
        api(f"issues/comments/{comment['id']}", {"body": body}, "PATCH", token)

    def timeout(*_):
        raise TimeoutError("İş süresi doldu.")

    signal.signal(signal.SIGALRM, timeout)
    signal.alarm(50 * 60)
    try:
        with tempfile.TemporaryDirectory() as directory:
            execute(Work(task, Path(directory), token), token, publish)
    except Exception as error:
        signal.alarm(0)
        reason = "Bu adım doğrulanamadı. İş tamamlanmadı, yeniden denenebilir."
        if isinstance(error, Stopped):
            reason = str(error)
        elif isinstance(error, SecretFound):
            reason = "Gizli bilgi olabilecek bir değer bulunduğu için işlem durduruldu."
        elif isinstance(error, UnexpectedImage):
            reason = "Beklenmeyen veya karşılaştırması doğrulanamayan bir ekran görüntüsü nedeniyle işlem durduruldu."
        publish(progress(role, stuck=True, reason=reason))
        raise
    finally:
        signal.alarm(0)


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        # Exceptions may contain CLI arguments, issue text or test output.
        sys.exit(f"İş tamamlanamadı ({type(error).__name__}).")
