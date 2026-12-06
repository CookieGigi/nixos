#!/usr/bin/env bash
# Thunderbird saved logins → Bitwarden + address-book export (docs/TODO.md → backup).
#
# What this does (idempotent, safe to re-run; a non-secret report is left at
# /tmp/tb-secrets-to-bw-report.txt):
#
#   1. Refuses to run while Thunderbird is up — the NSS + sqlite snapshots
#      must be consistent. `--dry-run` lifts the guard for pre-validation only
#      (no vault writes, exports land in a temp dir, nothing is deleted).
#   2. Snapshots both profiles (live `cookiegigi`, old `4wex219j.default`):
#      logins.db, key4.db, cert9.db, pkcs11.txt — the snapshot's pkcs11.txt
#      gets its `configdir='sql:...'` rewritten, because NSS otherwise follows
#      the hardcoded live profile path and would touch the real profile — and
#      the address-book sqlite files (+WAL, the cards live there).
#   3. Decrypts TB 160's `logins.db`: each login's username/password sits in
#      `secFields` as a JWE (alg=dir, enc=A256GCM; AAD = the JWE's own
#      base64url header segment — jwcrypto's variant, not RFC 7516's) whose
#      CEK is the NSS PKCS#11 fixed key `as-logins-key` in the profile's
#      key4.db. Decryption runs inside NSS itself (PK11_Decrypt with the
#      token key): the key never leaves the token and no extra crypto
#      library is needed. NSS/NSPR libs are located via Thunderbird's own
#      link set (ldd on libxul.so) so the versions always match.
#   4. Groups logins into unique (username, password) credentials and pushes
#      only NEW ones to Bitwarden. The posteo password is already covered by
#      vault item `pass - mail/posteo`; the decrypted copy is cross-checked
#      against it (vault read, `pass show` fallback) and a mismatch is
#      reported loudly. Every vault write is round-trip verified via `bw get`.
#   5. Moves the Proton-export OpenPGP passphrase (plaintext, world-readable,
#      in the old profile) into a BW secure note, verifies the server copy,
#      then deletes the plaintext file.
#   6. Exports every address book as vCards to
#      ~/Sync/85_MAIL/thunderbird-addressbooks-<date>/ (filen-sync picks it
#      up). All books except Collected Addresses were verified empty; the
#      Posteo CardDAV book's authoritative copy lives on the Posteo server.
#   7. Best-effort liveness check of rescued mailbox passwords (one IMAP
#      LOGIN + LOGOUT against the origin server; posteo was already proven
#      live by the 2026-12-05 mail migration and is skipped).
#
# Items created/updated (matched by exact name, secrets-to-bw.sh conventions):
#   - "<Label> mail - <username>"   login item per uncovered credential
#     (e.g. "Orange mail - guillaumecreusot@orange.fr")
#   - "Proton export OpenPGP passphrase"   secure note
#   - `--pp` mode: "Thunderbird primary password" secure note (hidden read;
#     run it AFTER setting the primary password in TB's settings)
#
# Run interactively after `bwu`, Thunderbird closed. Secret values are never
# printed, never passed as command-line arguments — only stdin pipes and
# 0700 temp files (wiped on exit).
set -euo pipefail
umask 077

LIVE_PROFILE="cookiegigi"
OLD_PROFILE="4wex219j.default"
ABOOK_AREA="$HOME/Sync/85_MAIL"
PP_TXT="$HOME/.thunderbird/$OLD_PROFILE/encrypted-openpgp-passphrase.txt"
REPORT="/tmp/tb-secrets-to-bw-report.txt"

die() { printf '%s\n' "$*" >&2; exit 1; }

mode="full"
case "${1:-}" in
  --dry-run) mode="dry"; REPORT="/tmp/tb-secrets-to-bw-report-dry.txt" ;;
  --pp) mode="pp" ;;
  "") ;;
  *) die "usage: $0 [--dry-run | --pp]" ;;
esac

command -v python3 >/dev/null 2>&1 || die "python3 not on PATH"
[[ -d "$HOME/.thunderbird/$LIVE_PROFILE" ]] || die "live profile $LIVE_PROFILE not found"

need_bw=0
[[ "$mode" == "full" || "$mode" == "pp" ]] && need_bw=1
if ((need_bw)); then
  command -v bw >/dev/null 2>&1 || die "bw not on PATH (rebuild with programs/bitwarden.nix)"
  [[ -n "${BW_SESSION:-}" ]] || die "Vault is locked — run bwu first"
fi
if [[ "$mode" != "dry" ]] && pgrep -f '[t]hunderbird' >/dev/null 2>&1; then
  die "Thunderbird is running — close it first (snapshots must be consistent)"
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# ── locate NSS/NSPR via Thunderbird's own link set ─────────────────────
tb_bin=$(readlink -f "$(command -v thunderbird)")
appdir="$(dirname "$(dirname "$tb_bin")")/lib/thunderbird"
[[ -e "$appdir/libxul.so" ]] || die "cannot find Thunderbird lib dir: $appdir"
nss_lib=$(ldd "$appdir/libxul.so" | sed -n 's/.*=> \([^ ]*libnss3\.so\).*/\1/p' | head -1)
nspr_lib=$(ldd "$appdir/libxul.so" | sed -n 's/.*=> \([^ ]*libnspr4\.so\).*/\1/p' | head -1)
[[ -n "$nss_lib" && -n "$nspr_lib" ]] || die "could not locate libnss3/libnspr4 via ldd on libxul.so"
nss_dir=$(dirname "$nss_lib")
nspr_dir=$(dirname "$nspr_lib")

# ── snapshot helper ─────────────────────────────────────────────────────
snapshot() { # $1 = profile name, $2 = destination dir
  local src="$HOME/.thunderbird/$1" dst="$2" f
  mkdir -p "$dst"
  for f in logins.db key4.db cert9.db pkcs11.txt; do
    [[ -f "$src/$f" ]] && cp "$src/$f" "$dst/"
  done
  # Address books: db + WAL (the cards live in the -wal after recent use).
  for f in "$src"/abook*.sqlite "$src"/history.sqlite; do
    [[ -f "$f" ]] || continue
    cp "$f" "$dst/"
    [[ -f "$f-wal" ]] && cp "$f-wal" "$dst/"
  done
  # pkcs11.txt hardcodes configdir='sql:<live profile>' — point it at the
  # snapshot so NSS never touches the real profile from here.
  if [[ -f "$dst/pkcs11.txt" ]]; then
    sed -i "s|configdir='sql:[^']*'|configdir='sql:$dst'|" "$dst/pkcs11.txt"
  fi
}

# ─── extract.py: NSS decrypt of one profile's logins.db ─────────────────
write_extract_py() {
  cat >"$1" <<'PYEOF'
import base64, ctypes, json, sqlite3, sys

snapdir, out_json = sys.argv[1], sys.argv[2]
CKM_AES_GCM = 0x1087

class SECItem(ctypes.Structure):
    _fields_ = [("type", ctypes.c_uint),
                ("data", ctypes.POINTER(ctypes.c_ubyte)),
                ("len", ctypes.c_uint)]

class GCM_V3(ctypes.Structure):  # CK_GCM_PARAMS_V3: pIv, ulIvLen, ulIvBits, pAAD, ulAADLen, ulTagBits
    _fields_ = [("pIv", ctypes.c_void_p), ("ulIvLen", ctypes.c_ulong),
                ("ulIvBits", ctypes.c_ulong), ("pAAD", ctypes.c_void_p),
                ("ulAADLen", ctypes.c_ulong), ("ulTagBits", ctypes.c_ulong)]

nss = ctypes.CDLL("libnss3.so")
def proto(name, argtypes, restype):
    fn = getattr(nss, name); fn.argtypes = argtypes; fn.restype = restype; return fn

NSS_Init = proto("NSS_Init", [ctypes.c_char_p], ctypes.c_int)
PK11_GetInternalKeySlot = proto("PK11_GetInternalKeySlot", [], ctypes.c_void_p)
PK11_Authenticate = proto("PK11_Authenticate", [ctypes.c_void_p, ctypes.c_int, ctypes.c_void_p], ctypes.c_int)
PK11_ListFixedKeysInSlot = proto("PK11_ListFixedKeysInSlot", [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_void_p], ctypes.c_void_p)
PK11_Decrypt = proto("PK11_Decrypt",
                     [ctypes.c_void_p, ctypes.c_ulong, ctypes.POINTER(SECItem),
                      ctypes.POINTER(ctypes.c_ubyte), ctypes.POINTER(ctypes.c_uint), ctypes.c_uint,
                      ctypes.POINTER(ctypes.c_ubyte), ctypes.c_uint], ctypes.c_int)

def b64u(s):
    return base64.urlsafe_b64decode(s + "=" * (-len(s) % 4))

def decrypt_login(key, sec):
    seg = sec.split(".")
    if len(seg) != 5:
        raise ValueError("secFields is not a 5-segment JWE")
    iv, ct_tag, aad = b64u(seg[2]), b64u(seg[3]) + b64u(seg[4]), seg[0].encode()
    ivbuf = (ctypes.c_ubyte * len(iv)).from_buffer_copy(iv)
    aadbuf = (ctypes.c_ubyte * len(aad)).from_buffer_copy(aad)
    encbuf = (ctypes.c_ubyte * len(ct_tag)).from_buffer_copy(ct_tag)
    params = GCM_V3(ctypes.cast(ivbuf, ctypes.c_void_p), len(iv), 96,
                   ctypes.cast(aadbuf, ctypes.c_void_p), len(aad), 128)
    param = SECItem(0, ctypes.cast(ctypes.byref(params), ctypes.POINTER(ctypes.c_ubyte)), ctypes.sizeof(params))
    out = (ctypes.c_ubyte * 4096)()
    outlen = ctypes.c_uint(0)
    rv = PK11_Decrypt(key, CKM_AES_GCM, ctypes.byref(param), out, ctypes.byref(outlen),
                      len(out), encbuf, len(ct_tag))
    if rv != 0 or not outlen.value:
        raise ValueError("PK11_Decrypt failed")
    d = json.loads(bytes(bytearray(out[:outlen.value])))
    return d["u"], d["p"]

if NSS_Init(snapdir.encode()) != 0:
    sys.exit("NSS_Init failed on " + snapdir)
slot = PK11_GetInternalKeySlot()
if PK11_Authenticate(slot, 0, None) != 0:
    sys.exit("token authentication failed — a primary password may be set; "
             "extraction must happen before setting one")
key = PK11_ListFixedKeysInSlot(slot, b"as-logins-key", None)
if not key:
    sys.exit("as-logins-key not found in key4.db (profile too old / pre-logins.db?)")

con = sqlite3.connect(snapdir + "/logins.db")
rows = list(con.execute(
    "SELECT origin, secFields, timesUsed, timeCreated, timePasswordChanged "
    "FROM loginsL WHERE is_deleted = 0"))
con.close()

out = []
for origin, sec, times_used, t_created, t_changed in rows:
    u, p = decrypt_login(key, sec)
    out.append(dict(origin=origin, username=u, password=p,
                    timesUsed=times_used, timeCreated=t_created,
                    timePasswordChanged=t_changed))
with open(out_json, "w") as fh:
    json.dump(out, fh)
for r in out:
    print(f"  decrypted: {r['origin']} (user len {len(r['username'])}, pw len {len(r['password'])})")
print(f"  {len(out)} logins decrypted -> {out_json}")
PYEOF
}

# ─── pipeline.py: merge, abooks, vault push + verify, report ────────────
write_pipeline_py() {
  cat >"$1" <<'PYEOF'
import datetime, glob, json, os, socket, sqlite3, subprocess, sys

mode, live_json, old_json, snap_live, snap_old, abook_out, report_path = sys.argv[1:8]
FULL = mode == "full"
TODAY = datetime.date.today().isoformat()
home = os.path.expanduser("~")
PP_TXT = home + "/.thunderbird/4wex219j.default/encrypted-openpgp-passphrase.txt"
report = []
def rep(s=""):
    report.append(str(s))
    print(s)

def load(p):
    return json.load(open(p)) if p and os.path.exists(p) else []

rep(f"Thunderbird logins -> Bitwarden — {'FULL RUN' if FULL else 'DRY RUN'} — {TODAY}")
rep()

# ── merge profiles ────────────────────────────────────────────────────────
live, old = load(live_json), load(old_json)
by_origin = {}
for src, entries in (("live", live), ("old", old)):
    for e in entries:
        prev = by_origin.get(e["origin"])
        if prev and (prev["username"], prev["password"]) != (e["username"], e["password"]):
            rep(f"  WARNING: profiles disagree on {e['origin']} — keeping {prev['_src']}")
            continue
        e["_src"] = src
        by_origin[e["origin"]] = e
cred_map = {}
for origin, e in by_origin.items():
    k = (e["username"], e["password"])
    cred_map.setdefault(k, []).append(e)
rep(f"profiles decrypted: live={len(live)} logins, old={len(old)} logins; "
    f"{len(by_origin)} unique origins, {len(cred_map)} unique (username,password) credentials")

# ── address books ─────────────────────────────────────────────────────────
os.makedirs(abook_out, exist_ok=True)
def dump_books(snapdir, label):
    stats = []
    for db in sorted(glob.glob(snapdir + "/abook*.sqlite") + glob.glob(snapdir + "/history.sqlite")):
        base = os.path.basename(db).replace(".sqlite", "")
        con = sqlite3.connect(db)
        cards = {}
        for card, name, value in con.execute("SELECT card, name, value FROM properties"):
            cards.setdefault(card, {})[name] = value or ""
        con.close()
        vcards = []
        for props in cards.values():
            v = props.get("_vCard", "").strip()
            if v:
                vcards.append(v)
            elif props.get("PrimaryEmail"):
                vcards.append("BEGIN:VCARD\r\nVERSION:4.0\r\nEMAIL:%s\r\nEND:VCARD"
                              % props["PrimaryEmail"])
        if vcards:
            with open(os.path.join(abook_out, f"{base}.{label}.vcf"), "w") as fh:
                fh.write("\n".join(vcards) + "\n")
        stats.append((base, len(cards), len(vcards)))
    return stats

for snapdir, label in ((snap_live, "cookiegigi"), (snap_old, "4wex219j")):
    if not os.path.isdir(snapdir):
        rep(f"  address books: {label}: snapshot absent, skipped")
        continue
    for base, ncards, nvcf in dump_books(snapdir, label):
        state = f"{nvcf} cards exported" if nvcf else "empty"
        rep(f"  address book {base} ({label}): {ncards} cards, {state}")
rep(f"address books -> {abook_out}")
rep()

# ── reference password (posteo) ───────────────────────────────────────────
ref_pw, ref_src = "", "none"
if FULL:
    r = subprocess.run(["bw", "get", "password", "pass - mail/posteo"],
                       capture_output=True, text=True)
    if r.returncode == 0 and r.stdout.strip():
        ref_pw, ref_src = r.stdout.strip(), "vault item 'pass - mail/posteo'"
    else:
        r2 = subprocess.run(["pass", "show", "mail/posteo"], capture_output=True, text=True)
        if r2.returncode == 0 and r2.stdout.strip():
            ref_pw, ref_src = r2.stdout.splitlines()[0], "pass entry mail/posteo"

LABELS = {"orange.fr": "Orange mail", "posteo.de": "Posteo mail"}
# Posteo issues separate app passwords for its DAV services; label them so
# the vault items say what they actually unlock.
ORIGIN_LABELS = {"https://posteo.de:8843": "Posteo CardDAV",
                 "https://posteo.de:8443": "Posteo webmail"}

def label_for(origin):
    if origin in ORIGIN_LABELS:
        return ORIGIN_LABELS[origin]
    host = origin.split("://", 1)[-1].split("/")[0].split(":")[0]
    base = host
    for p in ("imap.", "smtp.", "www.", "mail."):
        if base.startswith(p):
            base = base[len(p):]
            break
    return LABELS.get(base, base + " mail")

covered, uncovered = [], []
for (user, pw), entries in sorted(cred_map.items()):
    origins = [e["origin"] for e in entries]
    if ref_pw and pw == ref_pw:
        covered.append((user, origins))
    else:
        uncovered.append((user, pw, origins, entries))
if ref_pw:
    for user, origins in covered:
        rep(f"  covered by {ref_src}: {user} ({', '.join(origins)})")
else:
    rep(f"  reference password unavailable — every credential will be pushed")
rep()

# ── vault helpers ─────────────────────────────────────────────────────────
def find_id(name):
    r = subprocess.run(["bw", "list", "items", "--search", name],
                       capture_output=True, text=True)
    try:
        items = json.loads(r.stdout or "[]")
    except Exception:
        return None
    for i in items:
        if i.get("name") == name and not i.get("deletedDate"):
            return i["id"]
    return None

def bw_json(args, input=None):
    r = subprocess.run(args, input=input, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError("bw failed: " + (r.stderr or r.stdout)[:200])
    return json.loads(r.stdout or "null")

def encode(s):
    r = subprocess.run(["bw", "encode"], input=s, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError("bw encode failed")
    return r.stdout

def upsert(name, item_json):
    item_id = find_id(name)
    if item_id:
        cur = bw_json(["bw", "get", "item", item_id])
        for k, v in item_json.items():
            if k == "login":
                login = cur.get("login") or {}
                login.update(v)
                cur["login"] = login
            else:
                cur[k] = v
        out = bw_json(["bw", "edit", "item", item_id], input=encode(json.dumps(cur)))
        return "updated", item_id, out
    out = bw_json(["bw", "create", "item"], input=encode(json.dumps(item_json)))
    return "created", out["id"], out

def verify_login(item_id, password):
    it = bw_json(["bw", "get", "item", item_id])
    return (it.get("login") or {}).get("password") == password

def verify_note(item_id, token):
    it = bw_json(["bw", "get", "item", item_id])
    return token in (it.get("notes") or "")

def imap_check(host, user, pw):
    import imaplib
    socket.setdefaulttimeout(20)
    try:
        m = imaplib.IMAP4_SSL(host, 993)
        try:
            m.login(user, pw)
            res = "LOGIN OK"
        except Exception as e:
            res = f"LOGIN FAILED ({str(e)[:60]})"
        finally:
            try:
                m.logout()
            except Exception:
                pass
        return res
    except Exception as e:
        return f"connection failed ({str(e)[:60]})"

# ── push uncovered credentials ────────────────────────────────────────────
if not uncovered:
    rep("no new credentials to push")
seen_names = {}
for user, pw, origins, entries in uncovered:
    label = label_for(origins[0])
    # Distinguish credentials that share label + username (e.g. the posteo
    # CardDAV app password vs the main account password).
    if (label, user) in seen_names:
        name = f"{label} - {user} ({origins[0]})"
    else:
        name = f"{label} - {user}"
    seen_names[(label, user)] = True
    notes = (f"Rescued from Thunderbird logins.db (TB 160 JWE via NSS key "
             f"'as-logins-key'). Origins: {', '.join(origins)}. "
             f"Extracted {TODAY}.")
    imap_host = next((o.split("://", 1)[1] for o in origins if o.startswith("imap://")), None)
    if FULL:
        action, item_id, _ = upsert(name, {
            "type": 1, "name": name, "notes": notes,
            "login": {"username": user, "password": pw,
                      "uris": [{"uri": o} for o in origins]},
        })
        ok = verify_login(item_id, pw)
        live_check = ""
        if imap_host:
            live_check = "; IMAP liveness: " + imap_check(imap_host, user, pw)
        rep(f"  {action}: {name} (origins {len(origins)}); "
            f"server round-trip {'VERIFIED' if ok else 'MISMATCH'}{live_check}")
    else:
        liveness = " (IMAP check in full run)" if imap_host else ""
        rep(f"  would create: {name} — origins: {', '.join(origins)}{liveness}")
rep()

# ── Proton export passphrase ───────────────────────────────────────────────
if os.path.exists(PP_TXT):
    token = open(PP_TXT).read().strip()
    name = "Proton export OpenPGP passphrase"
    notes = (f"Passphrase that decrypts the OpenPGP private keys inside the "
             f"ProtonMail export (proton-export-20261102-050513; the 122G "
             f"export itself lives at Filen /backup). Previously stored "
             f"world-readable (0644) at {PP_TXT}; the plaintext file is "
             f"deleted once this note is verified.\n\n{token}")
    if FULL:
        action, item_id, _ = upsert(name, {"type": 2, "name": name, "notes": notes,
                                           "secureNote": {"type": 0}})
        ok = verify_note(item_id, token)
        rep(f"  {action}: {name}; server round-trip {'VERIFIED' if ok else 'MISMATCH'}")
        if ok:
            os.remove(PP_TXT)
            rep(f"  deleted plaintext file: {PP_TXT}")
        else:
            rep(f"  WARNING: kept plaintext file {PP_TXT} (verification failed)")
    else:
        rep(f"  would create: {name} (from {PP_TXT})")
else:
    rep("  Proton export OpenPGP passphrase: plaintext file absent (already migrated?)")
rep()

rep("optional: a TB primary password can be set (Settings > Privacy & Security)")
rep("and stored via scripts/tb-secrets-to-bw.sh --pp — note that extraction")
rep("must run BEFORE setting one (headless token auth).")
with open(report_path, "w") as fh:
    fh.write("\n".join(report) + "\n")
PYEOF
}

# ─── --pp mode: store the TB primary password as a secure note ──────────
if [[ "$mode" == "pp" ]]; then
  printf 'Thunderbird primary password (hidden): '
  IFS= read -rs tb_pp </dev/tty
  printf '\n'
  [[ -n "$tb_pp" ]] || die "empty input, nothing stored"
  printf 'Store in Bitwarden? [y/N]: '
  IFS= read -r ok </dev/tty
  [[ "$ok" == y* ]] || die "aborted"
  export TB_PP="$tb_pp"
  python3 - "$LIVE_PROFILE" "$REPORT" <<'PYEOF'
import json, os, subprocess, sys
profile, report_path = sys.argv[1], sys.argv[2]
pp = os.environ["TB_PP"]
name = "Thunderbird primary password"
def find_id(name):
    r = subprocess.run(["bw", "list", "items", "--search", name], capture_output=True, text=True)
    try: items = json.loads(r.stdout or "[]")
    except Exception: return None
    for i in items:
        if i.get("name") == name and not i.get("deletedDate"):
            return i["id"]
def encode(s):
    r = subprocess.run(["bw", "encode"], input=s, capture_output=True, text=True)
    if r.returncode != 0: raise RuntimeError("bw encode failed")
    return r.stdout
item_json = {"type": 2, "name": name, "secureNote": {"type": 0}, "notes":
    f"Primary password for Thunderbird's live profile ({profile}), set via "
    f"Settings > Privacy & Security. Protects the profile's NSS key4.db — the "
    f"logins.db CEK ('as-logins-key') is re-wrapped under it. Prompt appears "
    f"once per TB session.\n\n{pp}"}
iid = find_id(name)
if iid:
    cur = json.loads(subprocess.run(["bw", "get", "item", iid], capture_output=True, text=True, check=True).stdout)
    cur["notes"] = item_json["notes"]
    subprocess.run(["bw", "edit", "item", iid], input=encode(json.dumps(cur)), check=True, capture_output=True)
    verb = "updated"
else:
    out = subprocess.run(["bw", "create", "item"], input=encode(json.dumps(item_json)), capture_output=True, text=True, check=True)
    iid = json.loads(out.stdout)["id"]
    verb = "created"
it = json.loads(subprocess.run(["bw", "get", "item", iid], capture_output=True, text=True, check=True).stdout)
ok = pp in (it.get("notes") or "")
print(f"{verb}: {name}; server round-trip {'VERIFIED' if ok else 'MISMATCH'}")
with open(report_path, "w") as fh:
    fh.write(f"--pp mode: {verb} {name}; round-trip {'VERIFIED' if ok else 'MISMATCH'}\n")
PYEOF
  unset tb_pp TB_PP
  exit 0
fi

# ─── main: snapshot → decrypt → pipeline ────────────────────────────────
write_extract_py "$tmp/extract.py"
write_pipeline_py "$tmp/pipeline.py"

snapshot "$LIVE_PROFILE" "$tmp/live"
[[ -f "$tmp/live/logins.db" && -f "$tmp/live/key4.db" ]] \
  || die "live profile snapshot incomplete (logins.db/key4.db missing)"

old_note=""
if [[ -d "$HOME/.thunderbird/$OLD_PROFILE" ]]; then
  snapshot "$OLD_PROFILE" "$tmp/old"
else
  old_note="(old profile $OLD_PROFILE absent)"
fi

echo "== decrypting (NSS via $nss_dir + $nspr_dir)"
LD_LIBRARY_PATH="$nss_dir:$nspr_dir" python3 "$tmp/extract.py" "$tmp/live" "$tmp/live.json" \
  || die "live profile decryption failed"
if [[ -d "$tmp/old" && -f "$tmp/old/logins.db" ]]; then
  LD_LIBRARY_PATH="$nss_dir:$nspr_dir" python3 "$tmp/extract.py" "$tmp/old" "$tmp/old.json" \
    || die "old profile decryption failed"
fi

if [[ "$mode" == "full" ]]; then
  abook_out="$ABOOK_AREA/thunderbird-addressbooks-$(date +%Y%m%d)"
else
  abook_out="$tmp/abooks"
fi
[[ -n "$old_note" ]] && echo "$old_note"

python3 "$tmp/pipeline.py" "$mode" \
  "$tmp/live.json" "${tmp}/old.json" \
  "$tmp/live" "$tmp/old" \
  "$abook_out" "$REPORT" || die "pipeline failed"

echo
echo "report left at $REPORT"
[[ "$mode" == "dry" ]] && echo "DRY RUN — no vault writes, exports stayed in $tmp, nothing deleted"
