# Restic 3-2-1 backup — xps

Weekly (Sun 04:15, `restic-backup.timer`, `Persistent` — a sleeping laptop
catches up on wake) restic snapshots of `/persist/home/cookiegigi` — the
exact set `persistence.nix` curates — into **two encrypted repos**, giving
three copies on two media with one offsite:

| Copy | Location | Medium |
|------|----------|--------|
| 1 | the live tree on the laptop (NVMe) | — |
| 2 | `rest:http://192.168.1.49:8200/xps` → server `/backup/xps-restic` (HDD behind `medialuks`) | on-site second disk |
| 3 | `rclone:FILEN:90_BACKUPS/xps-restic` on the Filen drive (2.5 TiB plan) | offsite cloud |

Copy 3 rides `restic copy` from the LAN repo — the laptop never re-reads
the tree for the cloud copy, only missing blobs go over the uplink. The
cloud repo is reached through `filen webdav` (localhost:1901; started and
killed by the backup script; its `--w-user/--w-password` are proxy-specific
sops credentials, not Filen account credentials) + rclone's webdav backend.
`90_BACKUPS/` is sync-ignored, so repo files never land in `~/Sync`.

Why restic over btrbk (decision 2026-12-06): client-side encryption under a
per-repo password (both ends already LUKS, but the HDD copy is opaque even
to a server-side compromise), file-granular restores, built-in retention +
`check`, and no root path — btrfs send/receive would need root on both ends
and ships plaintext. btrbk remains the candidate for server-local
`/media` snapshots later.

## Secrets — `secrets/backup.yaml` (sops, both repo age recipients)

| Key | Used by | Notes |
|-----|---------|-------|
| `restic-repo-password` | xps: `RESTIC_PASSWORD_FILE` | **the only key to both repos** — save a Bitwarden copy (`bwu`, new item). Retrieve: `sops -d secrets/backup.yaml` |
| `restic-rest-password` | xps: `RESTIC_REST_PASSWORD` | HTTP basic auth user `xps` against the server's REST endpoint |
| `restic-htpasswd` | server: `services.restic.server.htpasswd-file` | bcrypt line for user `xps`, deployed to `/run/secrets/restic-htpasswd`, owner `restic` |
| `filen-webdav-user` / `filen-webdav-pass` | xps: the `filen webdav` proxy | plaintext; the script derives rclone's obscured form at runtime |

Two auth layers protect the LAN repo: HTTP basic (bcrypt) + restic's
client-side repo password. Filen already requires the account itself.

## Retention

- LAN repo: `forget --keep-weekly 8 --keep-monthly 12 --keep-yearly 3 --prune` every run.
- Filen repo: same `forget` (no weekly prune — WebDAV prune rewrites packs), then on the first run of each month: `prune` + `check` on the cloud repo and `check` on the LAN repo.

## Excludes (`restic-excludes` in `programs/backup.nix`)

Regenerable bulk that would bloat every snapshot: `.cache/uv`,
`.cache/opencode`, `**/node_modules|\.venv|target|\.direnv`, Steam +
Heroic game libraries (saves live in `~/Sync/82_GAMES`), the mbsync
staging Maildir (the 85_MAIL tars are the copy), `Projects/.pnpm-store`,
homelab `images/.storage` (regenerable container blobs), `**/.Trash-*`.
~120 GiB effective source out of 190 GiB on disk.

## Operations

```bash
systemctl --user list-timers restic-backup*         # next elapse
systemctl --user start restic-backup.service        # manual run
journalctl --user -u restic-backup -f               # progress
restic -r rest:http://192.168.1.49:8200/xps snapshots   # needs the env below
```

The unit exports `RESTIC_REST_USERNAME=xps`,
`RESTIC_REST_PASSWORD`, `RESTIC_PASSWORD_FILE=/run/secrets/restic-repo-password`
from sops (`/run/secrets`, 0400, this user). For manual restic commands,
source the same env:

```bash
export RESTIC_PASSWORD_FILE=/run/secrets/restic-repo-password
export RESTIC_REST_USERNAME=xps
export RESTIC_REST_PASSWORD="$(cat /run/secrets/restic-rest-password)"
```

Away from home: phase 0 exits 75 when `192.168.1.49:8200` is unreachable
and the unit retries hourly (`StartLimitIntervalSec = 0`); the cloud phase
only runs after the LAN phase, so one successful run covers both copies.

## Monitoring

The script runs `set -euo pipefail` — **any** phase failure now fails
the unit (hourly retry); before the monitoring work a failed
`restic backup` still reached `echo done` and exited 0. An EXIT trap
records every run into persisted `~/.local/state/backup-monitor/`
(`restic.json` + `events.log`), a daily noon `backup-freshness-check`
timer toasts when the last success is older than 2 months (weekly
re-nag), and 3 consecutive failures toast immediately. Contract, knobs,
and test recipes: `docs/backup-monitoring.md`.

## Restore

```bash
# single file (LAN repo) — paths in snapshots start with /persist/home/cookiegigi
restic -r rest:http://192.168.1.49:8200/xps restore latest \
  --target /tmp/restored --path "/persist/home/cookiegigi/Sync/85_MAIL"

# whole tree
restic -r rest:http://192.168.1.49:8200/xps restore latest --target /tmp/restored

# cloud-only restore (server down): start the proxy, then
filen webdav --w-user "$(cat /run/secrets/filen-webdav-user)" \
  --w-password "$(cat /run/secrets/filen-webdav-pass)" \
  --w-hostname 127.0.0.1 --w-port 1901 &
export RCLONE_CONFIG_FILEN_TYPE=webdav RCLONE_CONFIG_FILEN_URL=http://127.0.0.1:1901
export RCLONE_CONFIG_FILEN_VENDOR=other
export RCLONE_CONFIG_FILEN_USER="$(cat /run/secrets/filen-webdav-user)"
export RCLONE_CONFIG_FILEN_PASS="$(rclone obscure "$(cat /run/secrets/filen-webdav-pass)")"
restic -r rclone:FILEN:90_BACKUPS/xps-restic snapshots
```

The repo password is required for every path — if BW, sops and the laptop
are all lost, the backups are unreadable by design.

## Verification status

- 2026-12-06 route test (live Filen account): `filen webdav` proxy up,
  rclone webdav listing, `restic init/backup/restore` through
  `rclone:FILEN:90_BACKUPS/restic-route-test`, sha256-identical round-trip,
  test repo purged to Filen trash.
- First real run: pending the server switch (REST server + firewall +
  htpasswd secret ride `nixos-rebuild switch --flake .#server`); the xps
  side rides the next xps switch. Verify with `restic snapshots` on both
  repos, `restic check`, and a `restic restore` spot check byte-compared
  against the source. Expect the first LAN pass ≈ 1 h and the first Filen
  copy to be uplink-bound (hours) — `TimeoutStartSec` is 24 h for that.
