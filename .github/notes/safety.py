"""Fail closed before staging, pushing or publishing. Never include a match in errors."""

import base64
import binascii
import os
import re


class SecretFound(Exception):
    pass


# Also catch credentials other than those issued to this particular run.
KEY = re.compile(
    rb"(?:gh[pousr]_|github_pat_|sk-ant-|(?<![A-Za-z])sk-(?:proj-|svcacct-)?|xox[baprs]-)[a-zA-Z0-9_-]{12,}"
    rb"|(?:AKIA|ASIA)[A-Z0-9]{16}|AIza[\w-]{35}"
    rb"|eyJ[\w-]{12,}\.[\w-]{8,}\.[\w-]{8,}"
    rb"|-----BEGIN (?:[A-Z0-9 ]+ )?PRIVATE KEY-----"
    rb"|(?:CLAUDE_CODE_OAUTH_TOKEN|GH_TOKEN|GITHUB_TOKEN)\s*[:=]\s*['\"]?[\w.-]{8,}"
)
ENCODED = re.compile(rb"[A-Za-z0-9+/_-]{20,}={0,2}")


def scan(value, token=""):
    raw = value.encode() if isinstance(value, str) else value
    keys = [token, *(os.getenv(k) for k in ("GH_TOKEN", "GITHUB_TOKEN", "CLAUDE_CODE_OAUTH_TOKEN",
                                            "ACTIONS_ID_TOKEN_REQUEST_TOKEN"))]
    if KEY.search(raw):
        raise SecretFound
    for key in filter(None, keys):
        secret = key.encode()
        if any(part in raw for part in (secret, base64.b64encode(secret).rstrip(b"="),
                                        base64.urlsafe_b64encode(secret).rstrip(b"="))):
            raise SecretFound
    for match in ENCODED.finditer(raw):
        try:
            decoded = base64.b64decode(match[0] + b"===", altchars=b"-_")
        except binascii.Error:
            continue
        if KEY.search(decoded) or any(key.encode() in decoded for key in keys if key):
            raise SecretFound
