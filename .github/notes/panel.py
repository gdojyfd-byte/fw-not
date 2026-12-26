"""Read the event again on main. Never forward a GitHub conversation to the CLI."""

import json
import os
import re
from dataclasses import replace
from urllib.request import Request, urlopen

from protocol import APPROVE, FINISHED, OWNER, REPO, command, followup, initial, owner, plain, require


def request(url, token, data=None, method=None):
    payload = None if data is None else json.dumps(data).encode()
    headers = {"Authorization": "Bearer " + token, "Content-Type": "application/json"}
    with urlopen(Request(url, payload, headers, method=method), timeout=30) as response:
        return json.load(response)


def app_token(write):
    # Claude GitHub App OIDC exchange. Only this controller needs the app identity.
    oidc = request(os.environ["ACTIONS_ID_TOKEN_REQUEST_URL"] + "&audience=claude-code-github-action",
                   os.environ["ACTIONS_ID_TOKEN_REQUEST_TOKEN"])
    permissions = {"contents": "write" if write else "read", "issues": "write", "pull_requests": "read"}
    result = request("https://api.anthropic.com/api/github/github-app-token-exchange",
                     oidc["value"], {"permissions": permissions})
    return result.get("token") or result["app_token"]


def api(path, data=None, method=None, token=None):
    return request(f"https://api.github.com/repos/{REPO}/{path}", token or os.environ["GH_TOKEN"], data, method)


def verify_sources(task, event):
    # REST preserves the original author when a maintainer edits someone else's text.
    # Only the unedited issue and the bot's own replies may supply context.
    query = """
    query($number: Int!, $target: Int!) {
      repository(owner: "gdojyfd-byte", name: "fw-not") {
        issue(number: $number) { lastEditedAt }
        issueOrPullRequest(number: $target) {
          ... on Issue { comments(last: 100) { nodes { author { login } editor { login } } } }
          ... on PullRequest { comments(last: 100) { nodes { author { login } editor { login } } } }
        }
      }
    }"""
    result = request("https://api.github.com/graphql", os.environ["GH_TOKEN"],
                     {"query": query, "variables": {"number": task.number, "target": event["issue"]["number"]}})
    require(not result.get("errors"))
    repo = result["data"]["repository"]
    require(repo["issue"]["lastEditedAt"] is None)
    for row in repo["issueOrPullRequest"]["comments"]["nodes"]:
        login = (row["author"] or {}).get("login")
        if login in (OWNER, "claude", "claude[bot]") and row["editor"]:
            require(row["editor"]["login"] == login)


def history(number):
    for page in range(1, 101):
        rows = api(f"issues/{number}/comments?per_page=100&page={page}")
        for row in rows:
            if owner(row) and row["body"].startswith("@claude "):
                require(row["created_at"] == row["updated_at"])
                yield row
            elif row["user"]["login"] == "claude[bot]" and row["user"]["type"] == "Bot":
                yield row
        if len(rows) < 100:
            return
    raise ValueError("Yorum sınırı aşıldı.")


def approval(task, rows):
    for i, row in enumerate(rows):
        if owner(row) and row["body"].startswith(APPROVE):
            text = command(row["body"], task, "uygula")[len(APPROVE):]
            require(i and rows[i-1]["user"]["login"] == "claude[bot]")
            require(rows[i-1]["body"] == "PLAN:\n" + plain(text))
            return text
    return ""


def correction(pull, rows, body):
    require(owner(pull) and pull["state"] == "open" and pull["base"]["ref"] == "main")
    for side in ("base", "head"):
        repo = pull[side]["repo"]
        require(repo["full_name"] == REPO and repo["id"] == 1511178973)
    match = re.match(r"Closes #([1-9][0-9]*)\n\n", pull["body"])
    require(match)
    issue = api("issues/" + match[1])
    task = initial(issue)
    require(pull["head"]["ref"] == task.branch and re.fullmatch("[a-f0-9]{40}", pull["head"]["sha"]))
    description = pull["body"]
    if task.size == "özel":
        description = command(description, task, "pr-düzelt")
    plain(description)
    approved = approval(task, list(history(issue["number"])))
    require(approved)
    require(body.startswith("@claude "))
    change = plain(command(body, task, "pr-düzelt")[len("@claude "):])
    if change.startswith("Kaldığın yerden devam et."):
        last = rows[-1]
        require(last["body"].startswith(FINISHED) and "takıldı" in last["body"])
        resume = re.fullmatch(rf"Kaldığın yerden devam et\. Önceki oturumun yorum numarası {last['id']}\. "
                              r"İlk düzeltme isteğinin yorum numarası ([1-9][0-9]*)\.", change)
        require(resume)
        original = next(r for r in rows if owner(r) and r["id"] == int(resume[1]))
        change += "\n" + plain(command(original["body"], task, "pr-düzelt")[len("@claude "):])
    elif rows and rows[-1]["body"].startswith("SORU:"):
        original = next(r for r in reversed(rows) if owner(r))
        change = (plain(command(original["body"], task, "pr-düzelt")[len("@claude "):])
                  + "\n" + rows[-1]["body"] + "\nYanıt: " + change)
    return replace(task, mode="pr-düzelt", head=pull["head"]["sha"],
                   request=task.request + "\nOnaylı plan:\n" + approved + "\nPR düzeltmesi:\n" + change)


def validate(event, name):
    repo, issue = event["repository"], event["issue"]
    require(repo["full_name"] == REPO and repo["id"] == 1511178973 and repo["default_branch"] == "main")
    require(event["sender"]["login"] == OWNER and owner(issue) and issue["state"] == "open")
    number = issue["number"]
    require(type(number) is int and number > 0)
    current = api(f"issues/{number}")
    require(owner(current) and current["state"] == "open" and current["body"] == issue["body"])
    rows = list(history(number))
    if name == "issues":
        require(event["action"] == "opened" and not rows)
        return initial(issue)
    require(name == "issue_comment" and event["action"] == "created" and owner(event["comment"]))
    trigger = rows.pop()
    require(owner(trigger) and trigger["id"] == event["comment"]["id"] and trigger["body"] == event["comment"]["body"])
    body = trigger["body"].replace("\r\n", "\n")
    if "pull_request" in issue:
        return correction(api(f"pulls/{number}"), rows, body)
    task = initial(issue)
    require(rows and not owner(rows[-1]))
    mode, detail = followup(task, body, rows[-1], approval(task, rows))
    return replace(task, mode=mode, request=task.request + "\n" + mode + ":\n" + detail)
