#!/usr/bin/env bash
# Run from the repository root through the bootstrap-zot-oidc flake app.
set +x
set +v
set +a
set -euo pipefail
umask 077
ulimit -c 0
exec 1>/dev/null
export LC_ALL=C

die() {
  printf '%s\n' "$*" >&2
  exit 1
}

rotate=false
if [[ $# == 1 && "$1" == --rotate ]]; then
  rotate=true
elif [[ $# != 0 ]]; then
  die 'Usage: nix run path:.#bootstrap-zot-oidc [-- --rotate] (from the repository root)'
fi
secrets=secrets/secrets.yaml
[[ -f .sops.yaml && -f "$secrets" && ! -L "$secrets" ]] ||
  die 'Run from the repository root; .sops.yaml and a regular secrets/secrets.yaml are required.'
export SOPS_AGE_KEY_FILE="${SOPS_AGE_KEY_FILE:-/persist/var/lib/sops-nix/key.txt}"
[[ -r "$SOPS_AGE_KEY_FILE" ]] || die 'The SOPS age key file is not readable.'

lock=secrets/.bootstrap-zot-oidc.lock
mkdir -- "$lock" 2>/dev/null ||
  die 'Bootstrap lock exists; check for another running bootstrap before removing it.'
encrypted_tmp=
cleanup() {
  [[ -z "$encrypted_tmp" ]] || rm -f -- "$encrypted_tmp"
  rmdir -- "$lock"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

# Only ciphertext is stored in the working copy, including during SOPS set.
encrypted_tmp=$(mktemp secrets/.bootstrap-zot-oidc.XXXXXXXX.yaml)
cp -- "$secrets" "$encrypted_tmp"
original_checksum=$(sha256sum < "$encrypted_tmp")
# A root run (umask 077 + mv) would otherwise leave the file root-only and
# unreadable for the regular user's flake builds; restore the previous owner.
original_owner=$(stat -c '%u:%g' -- "$secrets")
# Both keys must change together: bootstrap requires both absent, --rotate both present.
if ! {
  sops --decrypt --input-type yaml --output-type json "$encrypted_tmp" |
    jq -e --argjson rotate "$rotate" \
      'type == "object"
      and (has("authelia-zot-client-secret") == $rotate)
      and (has("authelia-zot-client-digest") == $rotate)' >/dev/null
} 2>/dev/null; then
  die 'Cannot decrypt secrets or key state is wrong: use --rotate only when both authelia-zot-client-* keys already exist.'
fi

# Authelia generates and hashes the client secret internally; capture both
# values instead of passing a generated secret back in a --password argument.
if ! client=$(authelia crypto hash generate pbkdf2 --variant sha512 \
  --random --random.charset numeric-hex --random.length 64 2>/dev/null); then
  die 'Zot OIDC client generation failed.'
fi
# Secret and digest travel only through pipes and shell variables, never argv.
if ! creds=$(
  printf '%s' "$client" |
    jq -rRs 'capture("^Random Password: (?<secret>[0-9a-fA-F]{64})\nDigest: (?<digest>\\$pbkdf2-sha512\\$[^\r\n]+)$") | .secret, .digest' 2>/dev/null
); then
  die 'Could not parse the generated Zot OIDC client credentials.'
fi
unset client
secret=${creds%%$'\n'*}
digest=${creds#*$'\n'}
unset creds
[[ "$secret" =~ ^[0-9a-fA-F]{64}$ ]] || die 'Unexpected Zot OIDC client secret format.'
[[ "$digest" =~ ^\$pbkdf2-sha512 ]] || die 'Unexpected Zot OIDC client digest format.'

# Suppress tool diagnostics that could quote sensitive input on failure.
if ! {
  printf '%s' "$secret" | jq -Rs . |
    sops set --value-stdin "$encrypted_tmp" '["authelia-zot-client-secret"]' &&
    printf '%s' "$digest" | jq -Rs . |
    sops set --value-stdin "$encrypted_tmp" '["authelia-zot-client-digest"]'
} 2>/dev/null; then
  die 'Secret merge or encryption failed; the existing secrets file was not replaced.'
fi
unset secret digest

[[ -s "$encrypted_tmp" ]] || die 'Encryption produced an empty file.'
[[ -f "$secrets" && ! -L "$secrets" && "$(sha256sum < "$secrets")" == "$original_checksum" ]] ||
  die 'The secrets file changed during bootstrap; refusing to replace it.'
mv -fT -- "$encrypted_tmp" "$secrets"
encrypted_tmp=
if [[ $EUID -eq 0 ]]; then
  chown -- "$original_owner" "$secrets" ||
    die "Could not restore secrets-file ownership to $original_owner; fix it manually before building."
fi
printf '%s\n' \
  'Saved encrypted authelia-zot-client-secret and authelia-zot-client-digest to secrets/secrets.yaml.' \
  'No services were activated. Both keys must move together: deploy and restart zot and authelia.' >&2
