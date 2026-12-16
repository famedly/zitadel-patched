"""The browser side of tests/invite.sh: invite users, use up or let expire their
code, click "Resend Code" and activate with the new one."""

import html
import http.cookiejar
import json
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

ZITADEL, MAILPIT, PAT_FILE = sys.argv[1:]
PAT = open(PAT_FILE).read().strip()
PASSWORD = {"password": "Passw0rd!x", "passwordconfirm": "Passw0rd!x"}
NOTICE = "Falls deine Einladung noch offen ist, haben wir dir eine neue E-Mail geschickt."


def fetch(url, body=None, headers={}):
    data = None if body is None else json.dumps(body).encode()
    try:
        with urllib.request.urlopen(urllib.request.Request(url, data, headers)) as r:
            return json.load(r)
    except urllib.error.HTTPError as e:
        sys.exit(f"{url}: {e.code} {e.read().decode()}")


def api(path, body=None):
    return fetch(ZITADEL + path, body, {"Authorization": f"Bearer {PAT}", "Content-Type": "application/json"})


def mails(email, count):
    """The invitations to this address, newest first, as soon as there are `count` (at most 20s).

    Zitadel also mails "password changed" after an activation; that one does not count."""
    deadline = time.monotonic() + 20
    while True:
        inbox = fetch(f"{MAILPIT}/api/v1/messages?limit=200")["messages"]
        found = [m for m in inbox if m["To"][0]["Address"] == email and m["Subject"].startswith("Einladung")]
        if len(found) >= count or time.monotonic() > deadline:
            return found
        time.sleep(0.5)


def invite_link(mail):
    body = fetch(f"{MAILPIT}/api/v1/message/{mail['ID']}")["HTML"]
    return next(html.unescape(h) for h in re.findall(r'href="([^"]+)"', body) if "/user/invite" in h)


class Browser:
    def __init__(self, url):
        self.opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(http.cookiejar.CookieJar()))
        self.opener.addheaders = [("Accept-Language", "de")]
        self.page = self.opener.open(url).read().decode()

    def submit(self, **values):
        fields = {}
        for tag in re.findall(r"<input[^>]*>", self.page):
            if name := re.search(r'name="([^"]*)"', tag):
                value = re.search(r'value="([^"]*)"', tag)
                fields[name[1]] = html.unescape(value[1]) if value else ""
        action = html.unescape(re.search(r'<form action="([^"]+)"', self.page)[1])
        data = urllib.parse.urlencode(fields | values).encode()
        self.page = self.opener.open(urllib.parse.urljoin(ZITADEL, action), data).read().decode()

    def has_error(self):
        return "lgn-error-message" in self.page

    def has_notice(self):
        return NOTICE in html.unescape(self.page)


failed = False


def check(case, what, ok):
    global failed
    failed |= not ok
    print(f"{'ok  ' if ok else 'FAIL'} {case}: {what}", flush=True)


def invite(name):
    email = f"{name}@example.com"
    user = api("/v2/users/human", {
        "username": name,
        "profile": {"givenName": name, "familyName": "Test", "preferredLanguage": "de"},
        "email": {"email": email, "isVerified": True},
    })["userId"]
    api(f"/v2/users/{user}/invite_code", {"sendCode": {}})
    return user, email, invite_link(mails(email, 1)[0])


def resend(case, name, expire, tries, code={}):
    user, email, link = invite(name)
    if expire:
        time.sleep(21)
    browser = Browser(link)
    for _ in range(tries):
        browser.submit(resend="false", **code, **PASSWORD)
        check(case, "the code is refused", browser.has_error())
    browser.submit(resend="true")
    check(case, "the click is confirmed", browser.has_notice() and not browser.has_error())
    received = mails(email, 2)
    check(case, "a new mail arrives", len(received) == 2)
    if len(received) == 2:
        Browser(invite_link(received[0])).submit(resend="false", **PASSWORD)
        methods = api(f"/v2/users/{user}/authentication_methods").get("authMethodTypes", [])
        check(case, "the new code activates the account", methods == ["AUTHENTICATION_METHOD_TYPE_PASSWORD"])
    return email, link


resend("expired code, not tried", "untried", expire=True, tries=0)
resend("valid code, wrong three times", "wrong", expire=False, tries=3, code={"code": "WRONG1"})
email, link = resend("expired code, tried once", "expired", expire=True, tries=1)

case = "activated account"
before = len(mails(email, 1))
browser = Browser(link)
browser.submit(resend="true")
check(case, "the answer is the same", browser.has_notice() and not browser.has_error())
check(case, "no mail arrives", len(mails(email, before + 1)) == before)

sys.exit(failed)
