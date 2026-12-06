#!/usr/bin/env bash
# Run from the repository root through the rotate-authelia-password flake app.
set +x
set +v
set +a
set -euo pipefail
umask 077
ulimit -c 0
exec 1>/dev/null

die() {
  printf '%s\n' "$*" >&2
  exit 1
}

[[ $# == 0 ]] || die 'Usage: nix run path:.#rotate-authelia-password (from the repository root)'
secrets=secrets/secrets.yaml
[[ -f .sops.yaml && -f "$secrets" && ! -L "$secrets" ]] ||
  die 'Run from a directory holding .sops.yaml and a regular secrets/secrets.yaml.'
export SOPS_AGE_KEY_FILE="${SOPS_AGE_KEY_FILE:-/persist/var/lib/sops-nix/key.txt}"
[[ -r "$SOPS_AGE_KEY_FILE" ]] || die 'The SOPS age key file is not readable.'
exec 3<>/dev/tty
[[ -t 3 ]] || die 'An interactive terminal is required.'

lock=secrets/.rotate-authelia-password.lock
mkdir -- "$lock" 2>/dev/null || die 'Rotation lock exists; check for another running rotation before removing it.'
encrypted_tmp=
cleanup() {
  [[ -z "$encrypted_tmp" ]] || rm -f -- "$encrypted_tmp"
  rmdir -- "$lock"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

original_checksum=$(sha256sum < "$secrets")

if ! users_list=$(
  sops --decrypt --input-type yaml --output-type json "$secrets" 2>/dev/null |
    jq -er '."authelia-users" | fromjson | .users | keys | sort | join(", ")'
); then
  die 'Cannot read the users database from the secrets file.'
fi
printf 'Authelia users: %s\n' "$users_list" >&3
printf 'Username to rotate: ' >&3
IFS= read -r -u 3 username
printf '\n' >&3
[[ "$username" =~ ^[a-zA-Z0-9][a-zA-Z0-9_.-]*$ ]] || die 'Invalid username.'
if ! {
  sops --decrypt --input-type yaml --output-type json "$secrets" 2>/dev/null |
    jq -e --arg u "$username" '."authelia-users" | fromjson | .users | has($u)' >/dev/null
}; then
  die "No such Authelia user in authelia-users: $username"
fi

printf 'New password (input hidden): ' >&3
IFS= read -r -s -u 3 password
printf '\nConfirm new password (input hidden): ' >&3
IFS= read -r -s -u 3 confirmation
printf '\n' >&3
[[ -n "$password" && "$password" == "$confirmation" ]] || die 'Passwords must be nonempty and match.'

# Authelia requires a TTY on stdout for its password prompt, so it cannot be
# captured safely. Feed the password to Argon2 via a pipe, never argv or a file.
if ! password_hash=$(printf '%s' "$password" | python3 -I -c '
import sys
from argon2 import PasswordHasher
from argon2.low_level import Type
print(PasswordHasher(time_cost=3, memory_cost=65536, parallelism=4,
                     hash_len=32, salt_len=16, type=Type.ID)
      .hash(sys.stdin.buffer.read()))
' 2>/dev/null); then
  die 'Password hashing failed.'
fi
unset password confirmation
[[ "$password_hash" == \$argon2id\$* ]] || die 'Unexpected password hash format.'

# The password hash travels only through pipes: not argv, files or environment.
if ! update=$(printf '%s\0' "$username" "$password_hash" |
  jq -Rse 'split("\u0000")[:-1] as $v | {user: $v[0], hash: $v[1]}'); then
  die 'Could not assemble the update payload.'
fi
unset password_hash

encrypted_tmp=$(mktemp secrets/.rotate-authelia-password.XXXXXXXX.yaml)
# Only SOPS ciphertext reaches disk. Suppress tool diagnostics which could
# quote plaintext input on errors, and retain pipefail before replacing anything.
if ! {
  sops --decrypt --input-type yaml --output-type json "$secrets" |
    jq --slurpfile u <(printf '%s' "$update") '
      (."authelia-users" | fromjson | .users[$u[0].user].password = $u[0].hash | tojson) as $users |
      .["authelia-users"] = $users
    ' |
    sops --encrypt --config .sops.yaml --filename-override "$secrets" \
      --input-type json --output-type yaml /dev/stdin > "$encrypted_tmp"
} 2>/dev/null; then
  die 'Secret merge or encryption failed; the existing secrets file was not replaced.'
fi
unset update username

[[ -s "$encrypted_tmp" ]] || die 'Encryption produced an empty file.'
[[ ! -L "$secrets" && "$(sha256sum < "$secrets")" == "$original_checksum" ]] ||
  die 'The secrets file changed during rotation; refusing to replace it.'
mv -fT -- "$encrypted_tmp" "$secrets"
encrypted_tmp=
printf '%s\n' 'Password hash updated in secrets/secrets.yaml (encrypted).' \
  'Commit the change before activating it. After deploying, restart the Authelia container.' >&2
