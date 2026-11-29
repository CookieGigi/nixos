#!/usr/bin/env bash
# Push secrets to Bitwarden as individual vault items (docs/TODO.md → backup).
#
# Items created/updated (idempotent, matched by exact name):
#   - "SSH key - id_ed25519"        private key as attachment (exact bytes)
#   - "SSH public keys"            text of all ~/.ssh/*.pub
#   - "GPG secret keys"            armored export, one attachment per key
#   - "GPG key passphrase - <keyid>"  per-key passphrase item (only for
#                                  passphrase-protected keys; passphrase-less
#                                  keys export with no prompt, no item)
#   - "GPG public keys"            armored export
#   - "GPG revocation certs"       attachments from ~/.gnupg/openpgp-revocs.d
#   - "pass - <entry>"             one login item per password-store entry
#
# Run interactively after `bwu` (unlocked vault). Each protected GPG key is
# exported through pinentry — plain Enter answers an empty-passphrase key —
# and a matching 'GPG key passphrase - <keyid>' item records the passphrase
# (or its absence). `pass show` may prompt if the gpg-agent cache is cold.
# Secret values are never printed, never passed as command-line arguments —
# only stdin pipes and temp files (0700, wiped on exit).
#
# Configs/state (ssh config, known_hosts, gnupg pubring/trustdb, keyrings)
# go to Filen instead: scripts/config-to-filen.sh.
set -euo pipefail
umask 077

die() { printf '%s\n' "$*" >&2; exit 1; }

command -v bw >/dev/null 2>&1 || die "bw not on PATH (rebuild with programs/bitwarden.nix)"
command -v python3 >/dev/null 2>&1 || die "python3 not on PATH"
[[ -n "${BW_SESSION:-}" ]] || die "Vault is locked — run bwu first"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Item id for an exact-name match; empty string if absent.
find_id() {
  bw list items --search "$1" | python3 -c '
import json, sys
try:
    items = json.load(sys.stdin)
except Exception:
    items = []
want = sys.argv[1]
for i in items:
    if i.get("name") == want and not i.get("deletedDate"):
        print(i["id"])
        break
' "$1"
}

# Create-or-update a secure note item. $1 = name, $2 = notes file.
upsert_note() {
  local name=$1 nf=$2 id
  id=$(find_id "$name")
  if [[ -n "$id" ]]; then
    bw get item "$id" >"$tmp/current.json"
    python3 -c '
import json, sys
d = json.load(open(sys.argv[1]))
d["name"] = sys.argv[2]
d["notes"] = open(sys.argv[3]).read()
d["type"] = 2
d["secureNote"] = {"type": 0}
print(json.dumps(d))
' "$tmp/current.json" "$name" "$nf" >"$tmp/item.json"
    bw encode <"$tmp/item.json" | bw edit item "$id" >/dev/null
    printf '  updated: %s\n' "$name"
  else
    python3 -c '
import json, sys
print(json.dumps({
    "type": 2,
    "name": sys.argv[1],
    "notes": open(sys.argv[2]).read(),
    "secureNote": {"type": 0},
}))
' "$name" "$nf" >"$tmp/item.json"
    bw encode <"$tmp/item.json" | bw create item >/dev/null
    printf '  created: %s\n' "$name"
  fi
}

# Create-or-update a login item (for password-store entries).
# $1 = name, $2 = username, $3 = password file, $4 = notes file.
upsert_login() {
  local name=$1 user=$2 pwf=$3 nf=$4 id
  id=$(find_id "$name")
  if [[ -n "$id" ]]; then
    bw get item "$id" >"$tmp/current.json"
    python3 -c '
import json, sys
d = json.load(open(sys.argv[1]))
d["name"] = sys.argv[2]
d["notes"] = open(sys.argv[4]).read()
d["type"] = 1
login = d.get("login") or {}
login["username"] = sys.argv[3]
login["password"] = open(sys.argv[5]).read().rstrip("\n")
d["login"] = login
print(json.dumps(d))
' "$tmp/current.json" "$name" "$user" "$nf" "$pwf" >"$tmp/item.json"
    bw encode <"$tmp/item.json" | bw edit item "$id" >/dev/null
    printf '  updated: %s\n' "$name"
  else
    python3 -c '
import json, sys
print(json.dumps({
    "type": 1,
    "name": sys.argv[1],
    "notes": open(sys.argv[3]).read(),
    "login": {
        "username": sys.argv[2],
        "password": open(sys.argv[4]).read().rstrip("\n"),
        "uris": [],
    },
}))
' "$name" "$user" "$nf" "$pwf" >"$tmp/item.json"
    bw encode <"$tmp/item.json" | bw create item >/dev/null
    printf '  created: %s\n' "$name"
  fi
}

# Attach $1 (file) to the item named $2, unless an attachment with the same
# filename already exists.
ensure_attachment() {
  local file=$1 name=$2 id base
  id=$(find_id "$name")
  [[ -n "$id" ]] || die "ensure_attachment: no item named '$name'"
  base=$(basename "$file")
  if bw get item "$id" | python3 -c '
import json, sys
d = json.load(sys.stdin)
names = [a.get("fileName", "") for a in (d.get("attachments") or [])]
sys.exit(0 if sys.argv[1] in names else 1)
' "$base"; then
    printf '  attachment present: %s (%s)\n' "$name" "$base"
  else
    bw create attachment --file "$file" --itemid "$id" >/dev/null
    printf '  attachment uploaded: %s (%s)\n' "$name" "$base"
  fi
}

echo "Bitwarden vault: $(bw status | python3 -c 'import json,sys; print(json.load(sys.stdin)["userEmail"])')"
echo

# ── SSH ─────────────────────────────────────────────────────────────
for key in "$HOME"/.ssh/id_*; do
  [[ -f "$key" && "$key" != *.pub ]] || continue
  {
    echo "Private key from xps. Currently WITHOUT passphrase (consider: ssh-keygen -p)."
    echo
    echo "Restore:"
    echo "  mkdir -p ~/.ssh && chmod 700 ~/.ssh"
    echo "  # save the attachment as ~/.ssh/$(basename "$key")"
    echo "  chmod 600 ~/.ssh/$(basename "$key")"
    echo "  # sanity: ssh-keygen -y -f ~/.ssh/$(basename "$key")"
  } >"$tmp/notes.txt"
  upsert_note "SSH key - $(basename "$key")" "$tmp/notes.txt"
  ensure_attachment "$key" "SSH key - $(basename "$key")"
done

have_pub=0
for f in "$HOME"/.ssh/*.pub; do
  [[ -f "$f" ]] && have_pub=1
done
if ((have_pub)); then
  cat "$HOME"/.ssh/*.pub >"$tmp/pubkeys.txt"
  {
    echo "Authorized public keys (all ~/.ssh/*.pub)."
    echo
    cat "$HOME"/.ssh/*.pub
  } >"$tmp/notes.txt"
  upsert_note "SSH public keys" "$tmp/notes.txt"
fi

# ── GPG ─────────────────────────────────────────────────────────────
# One passphrase item + one armored export per secret key: keys may use
# different passphrases, so item names carry the keyid they unlock.
store_keyid=$(tail -c 16 <"$HOME/.password-store/.gpg-id" 2>/dev/null || true)
gpg_keys=$(gpg --list-secret-keys --with-colons | awk -F: '
  $1=="sec"{uid="(no uid)"; wantfpr=1}
  wantfpr==1 && $1=="fpr"{fpr=$10; wantfpr=2; next}
  wantfpr==2 && $1=="uid"{uid=$10; print fpr"|"uid; wantfpr=0; next}
  wantfpr==2 && $1=="ssb"{print fpr"|"uid; wantfpr=0; next}
')
covered_keys=""
while IFS='|' read -r fpr uid; do
  [[ -n "$fpr" ]] || continue
  keyid=$(printf '%s' "$fpr" | tail -c 16)

  # Truly unprotected keys export silently under --batch (pinentry forbidden).
  if gpg --batch --armor --export-secret-keys "$fpr" >"$tmp/gpg-secret-$keyid.asc" 2>/dev/null; then
    echo "  exported without passphrase: $keyid"
    covered_keys="$covered_keys
$keyid ($fpr) — stored WITHOUT passphrase"
    continue
  fi

  # Protected keys go through pinentry. A successful export IS the
  # verification: wrong passphrase or cancel fails it. If NO dialog
  # appears and the export fails instantly, the key is passphrase-less
  # (agent-internal protection, GnuPG 2.4): set a real passphrase with
  # `gpg --passwd <fpr>` and re-run this script.
  printf 'Key %s (%s):\n' "$keyid" "${uid:-no uid}"
  printf '  pinentry will ask for the key passphrase\n'
  ok=0
  for _attempt in 1 2; do
    if gpg --armor --export-secret-keys "$fpr" >"$tmp/gpg-secret-$keyid.asc" 2>/dev/null; then
      ok=1
      break
    fi
    printf '  export failed — retry via pinentry? (y/N): '
    read -r retry </dev/tty
    [[ "$retry" == y* ]] || break
  done
  if (( !ok )); then
    echo "  armored export impossible (passphrase-less key: GnuPG refuses export"
    echo "  without a client-supplied passphrase, and an empty one cannot be passed)"
    printf '  Attach the RAW key files instead? (Y/n): '
    read -r raw_ok </dev/tty
    if [[ "${raw_ok:-y}" == y* ]]; then
      # The umbrella item must exist before attachments can be attached.
      if [[ -z "$(find_id "GPG secret keys")" ]]; then
        echo "GPG secret-key material from xps (full notes follow below)." >"$tmp/notes.txt"
        upsert_note "GPG secret keys" "$tmp/notes.txt"
      fi
      grips=$(gpg --list-secret-keys --with-colons | awk -F: -v target="$fpr" '
        $1=="sec"{mode=0; wantfpr=1}
        wantfpr==1 && $1=="fpr"{if ($10==target) mode=1; wantfpr=0}
        mode==1 && $1=="grp"{print $10}
      ')
      n=0
      for grip in $grips; do
        src="$HOME/.gnupg/private-keys-v1.d/$grip.key"
        [[ -f "$src" ]] || continue
        # GnuPG finds key files by name: they MUST keep their
        # <full-keygrip>.key filename on restore.
        cp "$src" "$tmp/$grip.key"
        ensure_attachment "$tmp/$grip.key" "GPG secret keys"
        n=$((n+1))
      done
      if ((n)); then
        echo "  attached $n raw key file(s): $keyid"
        covered_keys="$covered_keys
$keyid ($fpr) — RAW key files, passphrase-less (pinentry answered with plain Enter)"
        {
          echo "GPG key $fpr has an EMPTY passphrase — every pinentry prompt for"
          echo "it is answered with a plain Enter (nothing to type, nothing to forget)."
          echo "uid: ${uid:-unknown}"
          [[ "$keyid" == "$store_keyid" ]] && echo "This key protects the live password-store (pass)."
        } >"$tmp/notes.txt"
        upsert_note "GPG key passphrase - $keyid" "$tmp/notes.txt"
        continue
      fi
    fi
    echo "  WARNING: could not export $keyid — key NOT covered by this backup"
    continue
  fi
  printf '  exported: %s\n' "$keyid"
  covered_keys="$covered_keys
$keyid ($fpr)"

  # Record the passphrase (or its absence) for disaster recovery.
  printf 'Does key %s have a passphrase to store? (y/N): ' "$keyid"
  read -r wants_store </dev/tty
  if [[ "$wants_store" == y* ]]; then
    printf 'Passphrase (hidden): '
    read -rs gpg_pw </dev/tty
    printf '\n'
    {
      echo "Passphrase for GPG key $fpr"
      echo "uid: ${uid:-unknown}"
      [[ "$keyid" == "$store_keyid" ]] && echo "This key protects the live password-store (pass)."
      echo
      printf '%s\n' "$gpg_pw"
    } >"$tmp/notes.txt"
    unset gpg_pw
  else
    {
      echo "GPG key $fpr has NO passphrase — pinentry prompts are answered"
      echo "with a plain Enter."
      echo "uid: ${uid:-unknown}"
      [[ "$keyid" == "$store_keyid" ]] && echo "This key protects the live password-store (pass)."
    } >"$tmp/notes.txt"
  fi
  upsert_note "GPG key passphrase - $keyid" "$tmp/notes.txt"
done <<<"$gpg_keys"

if [[ -n "$covered_keys" ]]; then
  {
    echo "Secret-key material from xps, attachments per key."
    echo "- Armored exports (gpg-secret-<keyid>.asc) stay protected by their"
    echo "  key's passphrase (see the 'GPG key passphrase - <keyid>' items)."
    echo "- Raw key files (<keygrip>.key) are passphrase-less keys copied"
    echo "  verbatim from private-keys-v1.d: usable by anyone with vault"
    echo "  access; every pinentry prompt for them is answered with a"
    echo "  plain Enter. GnuPG requires their exact <keygrip>.key filename."
    echo
    echo "Restore armored: gpg --import gpg-secret-<keyid>.asc"
    echo "Restore raw: mkdir -p ~/.gnupg/private-keys-v1.d && chmod 700 ~/.gnupg"
    echo "  cp <keygrip>.key ~/.gnupg/private-keys-v1.d/ && chmod 600 ~/.gnupg/private-keys-v1.d/*.key"
    echo "  # restore gpg-agent.conf into ~/.gnupg (Filen archive) BEFORE the"
    echo "  # first gpg use — the agent reads its config only at startup"
    echo "  gpg-connect-agent reloadagent /bye   # or reboot"
    echo "  gpg --import <gpg-public-keys.asc>    # 'GPG public keys' item"
    echo "  # trustdb/ownertrust comes from the Filen config archive"
    echo "Covered keys:"
    printf '%s\n' "$covered_keys" | sed '/^$/d'
  } >"$tmp/notes.txt"
  upsert_note "GPG secret keys" "$tmp/notes.txt"
  for asc in "$tmp"/gpg-secret-*.asc; do
    # -s: a failed export leaves a 0-byte file behind; never attach those.
    [[ -s "$asc" ]] || continue
    ensure_attachment "$asc" "GPG secret keys"
  done
fi

if gpg --list-keys >/dev/null 2>&1; then
  gpg --armor --export >"$tmp/gpg-public-keys.asc"
  {
    echo "Armored export of all public keys from xps."
    echo
    gpg --list-keys --with-colons | awk -F: '$1=="fpr"{print $10}'
  } >"$tmp/notes.txt"
  upsert_note "GPG public keys" "$tmp/notes.txt"
  ensure_attachment "$tmp/gpg-public-keys.asc" "GPG public keys"
fi

have_rev=0
for rev in "$HOME/.gnupg/openpgp-revocs.d"/*.rev; do
  [[ -f "$rev" ]] && have_rev=1
done
if ((have_rev)); then
  {
    echo "Revocation certificates from xps (~/.gnupg/openpgp-revocs.d)."
    echo "WARNING: importing one permanently revokes the key — only do it"
    echo "deliberately (compromise / lost passphrase)."
    echo
    ls "$HOME/.gnupg/openpgp-revocs.d"/*.rev 2>/dev/null | xargs -n1 basename
  } >"$tmp/notes.txt"
  upsert_note "GPG revocation certs" "$tmp/notes.txt"
  for rev in "$HOME/.gnupg/openpgp-revocs.d"/*.rev; do
    [[ -f "$rev" ]] || continue
    ensure_attachment "$rev" "GPG revocation certs"
  done
fi

# ── password-store entries → login items ────────────────────────────
while IFS= read -r entry; do
  [[ -n "$entry" ]] || continue
  pass show "$entry" >"$tmp/pass.txt" 2>/dev/null || die "pass show failed: $entry"
  {
    head -n1 "$tmp/pass.txt"
  } >"$tmp/pw.txt"
  tail -n+2 "$tmp/pass.txt" >"$tmp/rest.txt" || true
  user=$(sed -nE 's/^(user|username|login):[[:space:]]*//p' "$tmp/rest.txt" | head -1)
  {
    echo "Copied from password-store (pass: $entry)."
    if [[ -s "$tmp/rest.txt" ]]; then
      echo
      cat "$tmp/rest.txt"
    fi
  } >"$tmp/notes.txt"
  upsert_login "pass - $entry" "${user:-}" "$tmp/pw.txt" "$tmp/notes.txt"
done < <(find "$HOME/.password-store" -name '*.gpg' -printf '%P\n' | sed 's/\.gpg$//')

echo
if [[ -n "$covered_keys" ]]; then
  echo "Done. The only secret left exclusively in your head is the BW master"
  echo "password — everything else is now recoverable from the vault."
else
  echo "Done, but NO GPG secret keys are covered — accept the raw-keyfile"
  echo "fallback or set a passphrase with 'gpg --passwd <fpr>', then re-run."
fi
