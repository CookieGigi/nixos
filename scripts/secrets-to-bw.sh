#!/usr/bin/env bash
# Push secrets to Bitwarden as individual vault items (docs/TODO.md → backup).
#
# Items created/updated (idempotent, matched by exact name):
#   - "SSH key - id_ed25519"        private key as attachment (exact bytes)
#   - "SSH public keys"            text of all ~/.ssh/*.pub
#   - "GPG secret keys"            armored export (passphrase-protected)
#   - "GPG public keys"            armored export
#   - "GPG revocation certs"       attachments from ~/.gnupg/openpgp-revocs.d
#   - "pass - <entry>"             one login item per password-store entry
#
# Run interactively after `bwu` (unlocked vault). GPG export and `pass show`
# may prompt (key passphrase / pinentry). Secret values are never printed,
# never passed as command-line arguments — only stdin pipes and temp files
# (0700, wiped on exit).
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

if compgen -G "$HOME/.ssh/*.pub" >/dev/null; then
  cat "$HOME"/.ssh/*.pub >"$tmp/pubkeys.txt"
  {
    echo "Authorized public keys (all ~/.ssh/*.pub)."
    echo
    cat "$HOME"/.ssh/*.pub
  } >"$tmp/notes.txt"
  upsert_note "SSH public keys" "$tmp/notes.txt"
fi

# ── GPG ─────────────────────────────────────────────────────────────
fps=$(gpg --list-secret-keys --with-colons | awk -F: '$1=="fpr"{print $10; exit}')
if [[ -n "$fps" ]]; then
  echo "GPG: exporting secret keys (pinentry may ask for the key passphrase)…"
  gpg --armor --export-secret-keys >"$tmp/gpg-secret-keys.asc"
  {
    echo "Armored export of all secret keys from xps. Stays passphrase-protected:"
    echo "without the GPG key passphrase this file is useless."
    echo "Primary fingerprint: $fps"
    echo
    echo "Restore:"
    echo "  # save the attachment as gpg-secret-keys.asc, then:"
    echo "  gpg --import gpg-secret-keys.asc"
    echo "  # ownertrust/trustdb comes from the Filen config archive"
  } >"$tmp/notes.txt"
  upsert_note "GPG secret keys" "$tmp/notes.txt"
  ensure_attachment "$tmp/gpg-secret-keys.asc" "GPG secret keys"

  gpg --armor --export >"$tmp/gpg-public-keys.asc"
  {
    echo "Armored export of all public keys from xps."
    echo
    gpg --list-keys --with-colons | awk -F: '$1=="fpr"{print $10}'
  } >"$tmp/notes.txt"
  upsert_note "GPG public keys" "$tmp/notes.txt"
  ensure_attachment "$tmp/gpg-public-keys.asc" "GPG public keys"
fi

if compgen -G "$HOME/.gnupg/openpgp-revocs.d/*.rev" >/dev/null; then
  {
    echo "Revocation certificates from xps (~/.gnupg/openpgp-revocs.d)."
    echo "WARNING: importing one permanently revokes the key — only do it"
    echo "deliberately (compromise / lost passphrase)."
    echo
    ls "$HOME/.gnupg/openpgp-revocs.d"/*.rev 2>/dev/null | xargs -n1 basename
  } >"$tmp/notes.txt"
  upsert_note "GPG revocation certs" "$tmp/notes.txt"
  for rev in "$HOME/.gnupg/openpgp-revocs.d"/*.rev; do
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
echo "Done. Still only in your head: the GPG key passphrase and the BW master"
echo "password — consider a manual BW item for the GPG passphrase."
