#!/usr/bin/env bash
# Run from the repository root through the bootstrap-zot flake app.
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
  die 'Usage: nix run path:.#bootstrap-zot [-- --rotate] (from the repository root)'
fi
secrets=secrets/secrets.yaml
[[ -f .sops.yaml && -f "$secrets" && ! -L "$secrets" ]] ||
  die 'Run from the repository root; .sops.yaml and a regular secrets/secrets.yaml are required.'
export SOPS_AGE_KEY_FILE="${SOPS_AGE_KEY_FILE:-/persist/var/lib/sops-nix/key.txt}"
[[ -r "$SOPS_AGE_KEY_FILE" ]] || die 'The SOPS age key file is not readable.'
exec 3<>/dev/tty
[[ -t 3 ]] || die 'An interactive terminal is required.'

lock=secrets/.bootstrap-zot.lock
mkdir -- "$lock" 2>/dev/null || die 'Bootstrap lock exists; check for another running bootstrap before removing it.'
encrypted_tmp=
terminal_state=
cleanup() {
  unset password confirmation
  [[ -z "$terminal_state" ]] || stty "$terminal_state" <&3 || true
  [[ -z "$encrypted_tmp" ]] || rm -f -- "$encrypted_tmp"
  rmdir -- "$lock"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

# Only ciphertext is stored in the working copy, including during SOPS set.
encrypted_tmp=$(mktemp secrets/.bootstrap-zot.XXXXXXXX.yaml)
cp -- "$secrets" "$encrypted_tmp"
original_checksum=$(sha256sum < "$encrypted_tmp")
if ! {
  sops --decrypt --input-type yaml --output-type json "$encrypted_tmp" |
    jq -e --argjson rotate "$rotate" \
      'type == "object" and (has("zot-htpasswd") == $rotate)' >/dev/null
} 2>/dev/null; then
  die 'Cannot decrypt secrets or key state is wrong: use --rotate only when zot-htpasswd already exists.'
fi

# Unset first so inherited exported variables cannot leak the password to children.
unset password confirmation
terminal_state=$(stty -g <&3)
stty -echo <&3
printf 'Password for caddy-publisher (input hidden): ' >&3
IFS= read -r -s -u 3 password
printf '\nConfirm password (input hidden): ' >&3
IFS= read -r -s -u 3 confirmation
stty "$terminal_state" <&3
terminal_state=
printf '\n' >&3
[[ -n "$password" && "$password" == "$confirmation" ]] || die 'Passwords must be nonempty and match.'
[[ ${#password} -le 72 ]] || die 'Bcrypt passwords must be at most 72 bytes.'

# Password and hash travel only through pipes, never external argv or plaintext files.
# Suppress diagnostics that could quote sensitive input on failure.
if ! {
  printf '%s\n' "$password" |
    htpasswd -niB -C 12 caddy-publisher |
    jq -Rs . |
    sops set --value-stdin "$encrypted_tmp" '["zot-htpasswd"]'
} 2>/dev/null; then
  die 'Password hashing or encryption failed; the existing secrets file was not replaced.'
fi
unset password confirmation

[[ -s "$encrypted_tmp" ]] || die 'Encryption produced an empty file.'
[[ -f "$secrets" && ! -L "$secrets" && "$(sha256sum < "$secrets")" == "$original_checksum" ]] ||
  die 'The secrets file changed during bootstrap; refusing to replace it.'
mv -fT -- "$encrypted_tmp" "$secrets"
encrypted_tmp=
printf '%s\n' 'Saved encrypted zot-htpasswd for caddy-publisher to secrets/secrets.yaml. No services were activated.' >&2
