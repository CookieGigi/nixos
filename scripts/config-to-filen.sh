#!/usr/bin/env bash
# Stage xps config/state and upload it to Filen (docs/TODO.md → backup).
#
# Keys go to Bitwarden items instead (scripts/secrets-to-bw.sh). This script
# covers the non-key side:
#   ssh/    config, known_hosts
#   gnupg/  gpg.conf, gpg-agent.conf, pubring.kbx, trustdb.gpg, crls.d
#   keyrings/  gnome-keyring binaries (app state, encrypted by login password)
#
# First run prompts for Filen credentials (saved under ~/.config/filen-cli,
# persisted). Archive lands in ~/backups/ (tmpfs!) and in Filen at
# $REMOTE_DIR (default /backups/xps-config).
#
# Usage: config-to-filen.sh [--no-upload]
#   --no-upload  stage only — inspect ~/backups/ without touching Filen
set -euo pipefail
umask 077

die() { printf '%s\n' "$*" >&2; exit 1; }

remote_dir="${REMOTE_DIR:-/backups/xps-config}"
upload=1
[[ "${1:-}" == "--no-upload" ]] && upload=0

[[ -d "$HOME/.local/share/keyrings" ]] || die "missing: $HOME/.local/share/keyrings"
[[ -e "$HOME/.gnupg/trustdb.gpg" ]] || die "missing: $HOME/.gnupg/trustdb.gpg"

stamp=$(date +%Y%m%d-%H%M%S)
name="xps-config-$stamp"
stage_dir="$HOME/backups"
archive="$stage_dir/$name.tar"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
root="$work/$name"
mkdir -p "$root/ssh" "$root/gnupg" "$root/keyrings"

cp -a "$HOME/.ssh/config" "$HOME/.ssh/known_hosts" "$root/ssh/" 2>/dev/null || true
for f in gpg.conf gpg-agent.conf pubring.kbx trustdb.gpg; do
  cp -a "$HOME/.gnupg/$f" "$root/gnupg/" 2>/dev/null || true
done
cp -a "$HOME/.gnupg/crls.d" "$root/gnupg/" 2>/dev/null || true
cp -a "$HOME/.local/share/keyrings/." "$root/keyrings/"

{
  echo "host: $(hostname)"
  echo "date: $(date -Is)"
  echo "see: docs/backup-secrets.md in the nixos repo for restore instructions"
  echo
  cd "$root" && find . -type f ! -name MANIFEST.txt -print0 | sort -z | xargs -0 sha256sum
} >"$root/MANIFEST.txt"

mkdir -p "$stage_dir"
tar -C "$work" -cf "$archive" "$name"
sum=$(sha256sum "$archive" | cut -d' ' -f1)
printf 'staged: %s\n  size: %s bytes\n  sha256: %s\n' \
  "$archive" "$(stat -c%s "$archive")" "$sum"

tar -tf "$archive" | sed 's/^/  /'

if (( upload )); then
  command -v filen >/dev/null 2>&1 || die "filen not on PATH (rebuild with programs/backup.nix)"
  who=$(filen whoami 2>/dev/null) || true
  [[ -n "$who" ]] || die "filen not logged in — run 'filen' once interactively to authenticate"
  filen mkdir "$remote_dir" 2>/dev/null || true
  filen upload "$archive" "$remote_dir"
  echo "uploaded to Filen: $remote_dir/$(basename "$archive")"
else
  echo "--no-upload: staged only"
fi

echo
echo "NOTE: ~/backups is tmpfs (wiped on reboot) — the Filen copy is the keeper."
