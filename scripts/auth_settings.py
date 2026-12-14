#!/usr/bin/env python3
"""The live project's sign-in settings: what they are, what the app needs, and the change.

  python3 scripts/auth_settings.py show     every setting the app depends on, live value against needed
  python3 scripts/auth_settings.py security the security switches (passwords, codes, tokens), read-only
  python3 scripts/auth_settings.py harden   the server asks for the passwords the app asks for (8+,
                                            a capital, a small letter, a number); keeps a copy first
  python3 scripts/auth_settings.py apply    set the ones that hold no secret (codes, wording, addresses)
  python3 scripts/auth_settings.py apple    switch on Sign in with Apple for the app's bundle id
  RESEND_API_KEY=re_... python3 scripts/auth_settings.py smtp    send account email through Resend
  python3 scripts/auth_settings.py hook     or: have Supabase Auth call the auth-email function
                                            (deploy it first; the mail key stays in its secrets)

Why this exists: until 2026-11-11 the live project still had Supabase's defaults. The emails carried a
link to localhost instead of the 6-digit code the app asks for, codes were 8 digits long, and the
built-in mailer delivers only to members of the project, two emails an hour. Nobody else could sign up.

`apply` first saves the settings it is about to change to private/audits/, so they can be put back.
It uses the sign-in the Supabase CLI holds on this Mac (see scripts/db_apply.py). No secret is printed.
"""

import datetime
import json
import os
import re
import sys
import urllib.error
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import db_apply  # noqa: E402  (the same sign-in and project)

ROOT = db_apply.ROOT
BUNDLE_ID = "com.pausely.app.Pausely"
SUBJECT = "Your Pausely code: {{ .Token }}"
SENTENCES = {
    "confirmation": "Enter it in Pausely to finish creating your account.",
    "magic_link": "Enter it in Pausely to sign in.",
    "recovery": "Enter it in Pausely to choose a new password.",
}


KEYCHAIN_ITEM = "Pausely Resend API key"


def mail_key_from_keychain():
    """The Resend key, kept in this Mac's login Keychain and nowhere in the repository."""
    import subprocess
    found = subprocess.run(["security", "find-generic-password", "-s", KEYCHAIN_ITEM, "-a", "pausely", "-w"],
                           capture_output=True, text=True)
    return found.stdout.strip()


def call(method, body=None):
    request = urllib.request.Request(
        f"https://api.supabase.com/v1/projects/{db_apply.project_ref()}/config/auth",
        data=json.dumps(body).encode() if body is not None else None,
        headers={"Authorization": "Bearer " + db_apply.access_token(), "Content-Type": "application/json",
                 "User-Agent": "db-apply-script"},
        method=method)
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            return True, json.load(response)
    except urllib.error.HTTPError as error:
        return False, f"HTTP {error.code}: {error.read().decode(errors='replace')[:400]}"
    except urllib.error.URLError as error:
        return False, f"Could not reach Supabase: {error.reason}"


def email_page(sentence):
    """The one page all account emails share, from SUPABASE_EMAIL_TEMPLATES.md."""
    document = open(os.path.join(ROOT, "SUPABASE_EMAIL_TEMPLATES.md")).read()
    page = re.search(r"```html\n(.*?)\n```", document, re.S)
    if not page or "{{ .Token }}" not in page.group(1) or "SENTENCE" not in page.group(1):
        db_apply.fail("SUPABASE_EMAIL_TEMPLATES.md no longer holds the page with {{ .Token }} and SENTENCE.")
    return page.group(1).replace("SENTENCE", sentence)


def needed():
    """Settings that hold no secret."""
    settings = {
        "site_url": "https://pausely.pro",
        "uri_allow_list": "pausely://auth/confirm,pausely://auth/reset-password",
        "mailer_otp_length": 6,
    }
    for name, sentence in SENTENCES.items():
        settings[f"mailer_subjects_{name}"] = SUBJECT
        settings[f"mailer_templates_{name}_content"] = email_page(sentence)
    return settings


def short(value):
    text = " ".join(str(value).split())
    return text if len(text) <= 70 else text[:67] + "..."


def show():
    ok, live = call("GET")
    if not ok:
        db_apply.fail(live)
    wrong = 0
    print("Settings the app depends on (live value, then what it needs):")
    for key, want in needed().items():
        have = live.get(key)
        same = have == want
        wrong += 0 if same else 1
        print(f"  {'ok     ' if same else 'CHANGE '} {key}: {short(have)!r}" + ("" if same else f"  ->  {short(want)!r}"))
    for name in SENTENCES:
        body = live.get(f"mailer_templates_{name}_content") or ""
        code = "{{ .Token }}" in body
        wrong += 0 if code else 1
        print(f"  {'ok     ' if code else 'CHANGE '} the '{name}' email carries the 6-digit code: {'yes' if code else 'no'}")

    custom_mail = bool(live.get("smtp_host")) or bool(live.get("hook_send_email_enabled"))
    print("\nDelivery:")
    route = ("the auth-email function" if live.get("hook_send_email_enabled")
             else live.get("smtp_host") or "the built-in mailer (project members only)")
    print(f"  {'ok     ' if custom_mail else 'CHANGE '} account email goes through: {route}")
    hourly = live.get("rate_limit_email_sent")
    print(f"  {'ok     ' if (hourly or 0) >= 30 else 'CHANGE '} emails allowed per hour: {hourly}")
    apple = bool(live.get("external_apple_enabled")) and BUNDLE_ID in str(live.get("external_apple_client_id") or "")
    print(f"  {'ok     ' if apple else 'CHANGE '} Sign in with Apple is on for {BUNDLE_ID}: {'yes' if apple else 'no'}")
    wrong += (0 if custom_mail else 1) + (0 if (hourly or 0) >= 30 else 1) + (0 if apple else 1)
    print(f"\n{wrong} to change." if wrong else "\nEverything the app depends on is set.")
    return 1 if wrong else 0


PASSWORD_CHARACTERS = "abcdefghijklmnopqrstuvwxyz:ABCDEFGHIJKLMNOPQRSTUVWXYZ:0123456789"

# The security switches, read-only. Each: the setting, a plain name, what this app wants (a value, or a
# test) and why. Only these names are ever printed, so no secret the same page holds can be shown.
SECURITY = [
    ("mailer_autoconfirm", "accounts must confirm their address", False,
     "on, anyone could sign up with an address that is not theirs"),
    ("password_min_length", "shortest password the server takes", lambda v: (v or 0) >= 8,
     "the app asks for 8; the server should refuse shorter ones sent straight to the API"),
    ("password_required_characters", "characters every password needs", PASSWORD_CHARACTERS,
     "the app asks for a capital, a small letter and a number; the server should too"),
    ("password_hibp_enabled", "refuse passwords known from breaches", True,
     "Supabase checks HaveIBeenPwned (needs the Pro plan)"),
    ("mailer_otp_exp", "seconds an emailed code stays valid", lambda v: 0 < (v or 0) <= 3600,
     "the app accepts a code for an hour at most"),
    ("mailer_secure_email_change_enabled", "an address change is confirmed on both addresses", True,
     "a stolen session cannot quietly move the account to another address"),
    ("refresh_token_rotation_enabled", "sign-in tokens are replaced each time they are used", True,
     "a copied token stops working"),
    ("security_refresh_token_reuse_interval", "seconds an old token is still taken", lambda v: (v or 0) <= 10,
     "short, so a copied token is useless almost at once"),
    ("external_anonymous_users_enabled", "anonymous accounts", False,
     "the app never makes them; on, anyone can mint accounts without an address"),
    ("security_manual_linking_enabled", "linking sign-in methods by hand", False,
     "the app never links them"),
    ("external_phone_enabled", "sign-in by text message", False, "the app has no phone sign-in"),
    ("rate_limit_otp", "codes one address can ask for an hour", lambda v: 0 < (v or 0) <= 60,
     "a low ceiling stops code flooding"),
    ("rate_limit_verify", "code checks an hour from one place", lambda v: 0 < (v or 0) <= 360,
     "a 6-digit code must not be guessable by trying"),
    ("jwt_exp", "seconds a sign-in token lives", lambda v: 0 < (v or 0) <= 3600, "an hour or less"),
    ("security_captcha_enabled", "CAPTCHA on sign-up and sign-in", None,
     "for information: the app sends no CAPTCHA token, so turning it on would stop sign-ups"),
    ("mfa_totp_enroll_enabled", "authenticator-app second factor", None,
     "for information: the app has no second-factor screen yet"),
    ("sessions_timebox", "longest a session lives (seconds, 0 = no limit)", None, "for information"),
    ("sessions_inactivity_timeout", "session ends after this long unused (seconds, 0 = never)", None,
     "for information"),
]

EXPECTED_PROVIDERS = {"email", "apple"}


def security():
    """Read-only: the live sign-in security switches against what this app wants. Changes nothing."""
    ok, live = call("GET")
    if not ok:
        db_apply.fail(live)
    consider = 0
    print("Sign-in security (live value, then what this app wants):")
    for key, label, want, why in SECURITY:
        if key not in live:
            print(f"  ?       {label} ({key}): not reported by Supabase")
            continue
        have = live.get(key)
        if want is None:
            print(f"  info    {label}: {short(have)!r}. {why}")
            continue
        good = want(have) if callable(want) else have == want
        consider += 0 if good else 1
        wanted = "" if good or callable(want) else f"  ->  {short(want)!r}"
        print(f"  {'ok     ' if good else 'CONSIDER'} {label}: {short(have)!r}{wanted}" + ("" if good else f". {why}"))
    providers = sorted(key[len("external_"):-len("_enabled")] for key, value in live.items()
                       if key.startswith("external_") and key.endswith("_enabled")
                       and key != "external_anonymous_users_enabled" and value is True)
    extra = sorted(set(providers) - EXPECTED_PROVIDERS)
    consider += 1 if extra else 0
    print(f"  {'ok     ' if not extra else 'CONSIDER'} sign-in methods switched on: {', '.join(providers) or 'none'}"
          + (f". The app uses only email and Apple; switch off {', '.join(extra)}" if extra else ""))
    print(f"\n{consider} to consider." if consider else "\nEvery security switch is where this app wants it.")
    return 0


def keep_copy(live, keys):
    folder = os.path.join(ROOT, "private", "audits")
    os.makedirs(folder, exist_ok=True)
    path = os.path.join(folder, f"auth_settings_before_{datetime.datetime.now():%Y-%m-%d_%H%M%S}.json")
    json.dump({key: live.get(key) for key in keys}, open(path, "w"), indent=1)
    print(f"Saved the settings being replaced to {os.path.relpath(path, ROOT)}")


def change(settings, secret_keys=()):
    ok, live = call("GET")
    if not ok:
        db_apply.fail(live)
    keep_copy(live, [key for key in settings if key not in secret_keys])
    ok, result = call("PATCH", settings)
    if not ok:
        db_apply.fail(f"Nothing was changed. {result}")
    print("Changed:", ", ".join(key for key in settings if key not in secret_keys)
          + (" (and the mail password, not shown)" if secret_keys else ""))


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else ""
    if mode == "show":
        return show()
    if mode == "security":
        return security()
    if mode == "harden":
        # The server takes the same passwords the app's form does, so one sent straight to the API
        # cannot be weaker. Existing passwords keep working: the rule applies when one is set.
        change({"password_min_length": 8, "password_required_characters": PASSWORD_CHARACTERS})
        return security()
    if mode == "apply":
        change(needed())
        return show()
    if mode == "apple":
        change({"external_apple_enabled": True, "external_apple_client_id": BUNDLE_ID})
        return show()
    if mode == "smtp":
        key = os.environ.get("RESEND_API_KEY", "").strip() or mail_key_from_keychain()
        if not key.startswith("re_"):
            db_apply.fail("No mail key. Set RESEND_API_KEY for this one command, or store it in the Keychain:\n"
                          f'  security add-generic-password -U -a pausely -s "{KEYCHAIN_ITEM}" -w <key>')
        change({"smtp_host": "smtp.resend.com", "smtp_port": "465", "smtp_user": "resend", "smtp_pass": key,
                "smtp_admin_email": "hello@pausely.pro", "smtp_sender_name": "Pausely",
                "rate_limit_email_sent": 100}, secret_keys=("smtp_pass",))
        return show()
    if mode == "hook":
        return point_auth_at_the_email_function()
    db_apply.fail(__doc__)


def point_auth_at_the_email_function():
    """After `supabase functions deploy auth-email`: give the function and Supabase Auth one new signing
    secret, and have Supabase Auth call the function instead of the built-in mailer. The mail key stays
    where it is, in the function's own secrets. To go back: set hook_send_email_enabled to false."""
    import base64
    import subprocess
    import tempfile
    secret = "v1,whsec_" + base64.b64encode(os.urandom(32)).decode()
    with tempfile.NamedTemporaryFile("w", suffix=".env", delete=False) as handle:
        os.chmod(handle.name, 0o600)
        handle.write(f"SEND_EMAIL_HOOK_SECRET={secret}\n")
    try:
        done = subprocess.run(["supabase", "secrets", "set", "--env-file", handle.name,
                               "--project-ref", db_apply.project_ref()], capture_output=True, text=True)
    finally:
        os.remove(handle.name)
    if done.returncode != 0:
        db_apply.fail("The function's signing secret could not be set. Nothing else was changed.\n" + done.stderr[-300:])
    change({"hook_send_email_enabled": True,
            "hook_send_email_uri": f"https://{db_apply.project_ref()}.supabase.co/functions/v1/auth-email",
            "hook_send_email_secrets": secret}, secret_keys=("hook_send_email_secrets",))
    return show()


if __name__ == "__main__":
    sys.exit(main())
