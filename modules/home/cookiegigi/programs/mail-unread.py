"""On-demand IMAP unread counter for the notification center Mail row.

Prints one JSON object on stdout and always exits 0:

    {"unread": 3}        success
    {"error": "msg"}     failure (pass locked, network, auth)

The mailbox password is read from pass at runtime and never written
anywhere. The folder is queried with STATUS (UNSEEN), which is read-only:
checking the count never marks mail as seen, and the count is server-side
truth no matter which client read the mail (Thunderbird, neomutt, ...).

Usage: mail-unread [host] [user] [pass-key] [folder]
Defaults to the Posteo account; further accounts pass their own values.
"""

import imaplib
import json
import re
import ssl
import subprocess
import sys

PASS_TIMEOUT = 10
IMAP_TIMEOUT = 10


def emit(obj):
    json.dump(obj, sys.stdout)
    sys.stdout.write("\n")


def main():
    host = sys.argv[1] if len(sys.argv) > 1 else "posteo.de"
    user = sys.argv[2] if len(sys.argv) > 2 else "gcreusot@posteo.com"
    pass_key = sys.argv[3] if len(sys.argv) > 3 else "mail/posteo"
    folder = sys.argv[4] if len(sys.argv) > 4 else "INBOX"

    try:
        proc = subprocess.run(
            ["pass", "show", pass_key],
            capture_output=True,
            text=True,
            timeout=PASS_TIMEOUT,
        )
    except subprocess.TimeoutExpired:
        emit({"error": "pass timed out (agent locked?)"})
        return
    except OSError:
        emit({"error": "pass not found"})
        return
    if proc.returncode != 0:
        emit({"error": "pass locked or key missing"})
        return
    secret = proc.stdout.rstrip("\n")

    try:
        imap = imaplib.IMAP4_SSL(
            host,
            993,
            ssl_context=ssl.create_default_context(),
            timeout=IMAP_TIMEOUT,
        )
    except OSError:
        emit({"error": "cannot reach " + host})
        return
    try:
        try:
            imap.login(user, secret)
        except imaplib.IMAP4.error:
            emit({"error": "login failed"})
            return
        try:
            status, data = imap.status(folder, "(UNSEEN)")
        except imaplib.IMAP4.error:
            emit({"error": 'no folder "' + folder + '"'})
            return
        match = data and re.search(rb"UNSEEN (\d+)", data[0])
        if status != "OK" or not match:
            emit({"error": "unexpected server response"})
            return
        emit({"unread": int(match.group(1))})
    finally:
        try:
            imap.logout()
        except Exception:
            pass


if __name__ == "__main__":
    main()
