#!/usr/bin/env bash
# Push secrets to Bitwarden as individual vault items (docs/TODO.md → backup).
#
# Items created/updated (idempotent, matched by exact name):
#   - "SSH key - id_ed25519"        private key as attachment (exact bytes)
#   - "SSH public keys"            text of all ~/.ssh/*.pub
#   - "GPG secret keys"            armored export (passphrase-protected)
#   - "GPG key passphrase"         the passphrase itself (typed hidden, verified)
#   - "GPG public keys"            armored export
#   - "GPG revocation certs"       attachments from ~/.gnupg/openpgp-revocs.d
#   - "pass - <entry>"             one login item per password-store entry
#
# Run interactively after `bwu` (unlocked vault). The GPG passphrase is read
# hidden, verified against the primary key, and exported with it; `pass show`
# may prompt if the gpg-agent cache is cold. Secret values are never printed,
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
primary_fpr=$(gpg --list-secret-keys --with-colons | awk -F: '$1=="fpr"{print $10; exit}')
if [[ -n "$primary_fpr" ]]; then
  printf 'GPG key passphrase (stored as a BW item; input hidden): '
  read -rs gpg_pw
  printf '\n'
  [[ -n "$gpg_pw" ]] || die "empty passphrase — aborting"
  printf 'Confirm passphrase: '
  read -rs gpg_pw2
  printf '\n'
  [[ "$gpg_pw" == "$gpg_pw2" ]] || die "passphrases differ — aborting"
  unset gpg_pw2
  printf '%s\n' "$gpg_pw" >"$tmp/gpg-passphrase.txt"

  # Verify the entered passphrase against the primary key. Runs before any
  # agent cache is warmed, so this is a real check; abort without storing
  # anything if it fails.
  if ! gpg --batch --pinentry-mode loopback --passphrase-fd 0 --armor \
    --export-secret-keys "$primary_fpr" <"$tmp/gpg-passphrase.txt" >/dev/null 2>&1; then
    unset gpg_pw
    die "passphrase failed verification against $primary_fpr — nothing stored"
  fi
  echo "  GPG: passphrase verified against the primary key"

  # Export all secret keys with it; if a second key uses a different
  # passphrase, fall back to pinentry per key.
  if ! gpg --batch --pinentry-mode loopback --passphrase-fd 0 --armor \
    --export-secret-keys <"$tmp/gpg-passphrase.txt" >"$tmp/gpg-secret-keys.asc" 2>/dev/null; then
    echo "  GPG: not every key shares this passphrase — pinentry will ask per key"
    gpg --armor --export-secret-keys >"$tmp/gpg-secret-keys.asc"
  fi
  unset gpg_pw

  {
    echo "Armored export of all secret keys from xps. Stays passphrase-protected:"
    echo "the passphrase is in the 'GPG key passphrase' item."
    echo "Primary fingerprint: $primary_fpr"
    echo
    echo "Restore:"
    echo "  # save the attachment as gpg-secret-keys.asc, then:"
    echo "  gpg --import gpg-secret-keys.asc"
    echo "  # ownertrust/trustdb comes from the Filen config archive"
  } >"$tmp/notes.txt"
  upsert_note "GPG secret keys" "$tmp/notes.txt"
  ensure_attachment "$tmp/gpg-secret-keys.asc" "GPG secret keys"

  {
    echo "Passphrase protecting the GPG secret keys (see 'GPG secret keys')"
    echo "and the live password-store on xps. Needed after gpg --import"
    echo "and for reading pass entries."
    echo
    cat "$tmp/gpg-passphrase.txt"
  } >"$tmp/notes.txt"
  upsert_note "GPG key passphrase" "$tmp/notes.txt"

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
echo "Done. The only secret left exclusively in your head is the BW master"
echo "password — everything else is now recoverable from the vault."
