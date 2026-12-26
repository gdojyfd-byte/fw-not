import json
import os
import re
import signal
import sys
import tempfile
from pathlib import Path

from panel import api, app_token, validate, verify_sources
from protocol import OWNER, PEN, ROLES, decision, progress, require
from work import Work


def execute(work, token, publish):
    if work.task.mode == "plan":
        publish(decision(work.agent("planlayici")))
        return
    feedback = ""
    for _ in range(4):
        publish(progress("uygulayici"))
        selection = work.agent("uygulayici", feedback)
        if selection.startswith("SORU:"):
            publish(decision(selection))
            return
        tests = work.stage(selection)
        passed, output = work.test(tests)
        if not passed:
            feedback = "İlgili test başarısız. Düzelt.\n" + output
            continue
        # The panel can recover the branch even if review runs out of time.
        work.push(token)
        publish(progress("denetci"))
        passed, output = work.test(tests)
        if not passed:
            feedback = "Denetim testi başarısız. Düzelt.\n" + output
            continue
        diff = work.index("diff", "--cached", "--no-ext-diff", work.base)
        evidence = "\nTestler: " + ", ".join(tests) + "\n" + output + "\nFark:\n" + diff[:80000]
        review = work.agent("denetci", evidence)
        if review.startswith("DÜZELT:"):
            feedback = review
            continue
        require(review.startswith("UYGUN:"))
        publish(progress("raporlayici"))
        for _ in range(2):
            report = work.agent("raporlayici", review + "\nGeçen testler: " + ", ".join(tests))
            if PEN not in report and re.search("kalem|stylus|stroke|onyxsdk_pen|s[ -]pen", work.task.request + review + diff, re.I):
                report += "\n" + PEN
            report += "\nTüm testler PR'da çalışacak."
            if len(report.encode()) <= 2400 and re.search(r"İstenen 1 [✓✗]", report):
                require(work.remote() == work.head)
                publish(progress("raporlayici", report=report))
                return
        raise ValueError("Rapor biçimi doğrulanamadı.")
    raise ValueError("Denetim tamamlanamadı.")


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
    comment = api(f"issues/{event['issue']['number']}/comments", {"body": progress(role)}, token=token)
    require(comment["user"]["login"] == "claude[bot]")

    def publish(body):
        nonlocal role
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
            execute(Work(task, Path(directory)), token, publish)
    except Exception:
        signal.alarm(0)
        publish(progress(role, stuck=True))
        raise
    finally:
        signal.alarm(0)


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        # Exceptions may contain CLI arguments, issue text or test output.
        sys.exit(f"İş tamamlanamadı ({type(error).__name__}).")
